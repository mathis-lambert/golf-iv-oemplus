import Foundation

/// What a connector can bring to the app. Pages ask for one of these, never for a model of connector.
public enum Feature: String, CaseIterable, Sendable {
    /// Generic engine measurements, live and recorded.
    case drive
    /// Generic engine check: faults, frozen values, readiness, chassis number.
    case checkup
    /// Volkswagen access to every control unit: faults, measuring blocks, output tests, coding.
    case units

    public var title: String {
        switch self {
        case .drive: "Instruments et trajets"
        case .checkup: "Contrôle du moteur"
        case .units: "Tous les calculateurs"
        }
    }
    public var detail: String {
        switch self {
        case .drive: "Régime, vitesse, turbo, températures en direct"
        case .checkup: "Défauts moteur, valeurs figées, tests antipollution"
        case .units: "Défauts, mesures, actionneurs, réglages de base, adaptation, codage"
        }
    }
}

public enum ConnectorKind: String, Codable, CaseIterable, Sendable {
    case kkl, carly, bluetooth, serial, wifi

    public var title: String {
        switch self {
        case .kkl: "Câble KKL USB"
        case .carly: "Carly"
        case .bluetooth: "ELM327 Bluetooth"
        case .serial: "ELM327 USB"
        case .wifi: "ELM327 Wi-Fi"
        }
    }
    public var detail: String {
        switch self {
        case .kkl: "Puce FTDI, le câble de VCDS-Lite et VAG-COM 409.1"
        case .carly: "Le boîtier Carly Universal, sans son application"
        case .bluetooth: "Boîtiers basse consommation : Vgate, Veepeak, OBDLink…"
        case .serial: "Câble USB, ou boîtier Bluetooth déjà jumelé au Mac"
        case .wifi: "Boîtier qui crée son propre réseau"
        }
    }
    public var symbol: String {
        switch self {
        case .kkl, .serial: "cable.connector"
        case .carly, .bluetooth: "dot.radiowaves.left.and.right"
        case .wifi: "wifi"
        }
    }
    /// An ELM327 answers in whole messages and hides the byte by byte handshake most Volkswagen control units require.
    public var features: Set<Feature> { self == .kkl ? Set(Feature.allCases) : [.drive, .checkup] }
}

/// One connector the owner has used, or one the Mac sees now.
public struct Connector: Codable, Hashable, Identifiable, Sendable {
    public let kind: ConnectorKind
    public let name: String
    /// Serial path, Bluetooth identifier or "host:port".
    public let address: String
    public var id: String { kind.rawValue + address }
    public init(kind: ConnectorKind, name: String, address: String) {
        self.kind = kind
        self.name = name
        self.address = address
    }
}

/// Every connector, and the demonstration car, behind one contract.
public protocol CarLink: DiagnosticLink {
    nonisolated var features: Set<Feature> { get }
    /// Identity and fault memory of one control unit.
    func read(_ module: Module) async throws -> Reading
    /// Wakes the generic diagnosis of the engine.
    func startOBD() async throws
    /// One generic request, without address or checksum. One answer per control unit and per message.
    func obd(_ request: [UInt8]) async throws -> [[UInt8]]
    /// Voltage at the diagnostic socket, for the connectors that measure it.
    func voltage() async throws -> Double?
    /// Name given by the connector itself.
    func identify() async throws -> String
}

extension CarLink {
    public func voltage() async throws -> Double? { nil }

    /// Engine measurements, one round per second at most. A lost line is opened again for a minute.
    public func record(
        _ signals: Set<DriveSignal>, pause: Duration = .microseconds(Int(KLineTiming.expiry)),
        receive: @Sendable (DriveSample) async throws -> Void
    ) async throws {
        guard !signals.isEmpty else { throw LinkError.unsupported }
        var available = try await engine(signals)
        let start = ContinuousClock.now
        var next = start, last = start
        while true {
            try await Task.sleep(until: next, clock: .continuous)
            let now = ContinuousClock.now
            do {
                var values = [DriveSignal: Double]()
                for signal in available {
                    try Task.checkCancellation()
                    values[signal] = try await measure(signal)
                }
                last = now
                try await receive(DriveSample(second: Int(start.duration(to: now).components.seconds), values: values))
            } catch let error as LinkError where !error.final {
                while true {
                    try await Task.sleep(for: pause)
                    do {
                        available = try await engine(signals)
                        break
                    } catch let retry as LinkError {
                        guard !retry.final, last.duration(to: .now) < .seconds(60) else { throw error }
                    }
                }
            }
            next = max(next.advanced(by: .seconds(1)), .now)
        }
    }

    private func engine(_ signals: Set<DriveSignal>) async throws -> [DriveSignal] {
        try await startOBD()
        let pids = try await OBD.supported(obd([1, 0]))
        let found = DriveSignal.allCases.filter { signals.contains($0) && $0.pid.map(pids.contains) == true }
        guard !found.isEmpty else { throw LinkError.unsupported }
        return found
    }

    private func measure(_ signal: DriveSignal) async throws -> Double {
        guard let pid = signal.pid else { throw LinkError.unsupported }
        func once() async throws -> Double { try signal.decode(OBD.data(try await obd([1, pid]), of: [1, pid], count: signal == .rpm || signal == .flow ? 2 : 1)) }
        // One disturbed frame does not end the session.
        do { return try await once() } catch let error as LinkError where [.timeout, .malformed, .echo].contains(error) { return try await once() }
    }

    /// Everything the engine tells through generic diagnosis. Nothing is erased.
    public func checkup() async throws -> OBDReport {
        try await startOBD()
        var report = OBDReport()
        var pids = Set<UInt8>()
        for base in [UInt8(0), 0x20, 0x40] where base == 0 || pids.contains(base) {
            do { pids.formUnion(try await OBD.supported(obd([1, base]), base: base)) } catch let error as LinkError where base > 0 && !error.final {}
        }
        report.voltage = try? await voltage()
        if pids.contains(1) { report.status = OBDStatus(try OBD.data(try await obd([1, 1]), of: [1, 1], count: 4)) }
        for parameter in OBDParameter.allCases where pids.contains(parameter.rawValue) {
            try Task.checkCancellation()
            if let value = try await optional([1, parameter.rawValue], parameter.length).flatMap(parameter.decode) { report.values[parameter] = value }
        }
        // No answer means an empty memory for some engines and an unknown service for others: the counter decides.
        report.stored = try await codes(3)
        report.pending = try await codes(7)
        if report.stored == nil, report.status?.count == 0 { report.stored = [] }
        if let frozen = try await optional([2, 2, 0], 3), frozen[1] != 0 || frozen[2] != 0 {
            report.frozenBy = OBD.fault(frozen[1], frozen[2], pending: false)
            for parameter in OBDParameter.allCases where pids.contains(parameter.rawValue) {
                if let data = try await optional([2, parameter.rawValue, 0], parameter.length + 1), let value = parameter.decode(Array(data.dropFirst())) {
                    report.frozen[parameter] = value
                }
            }
        }
        if let answers = try await unless({ try await self.obd([9, 2]) }) { report.vin = OBD.vin(answers) }
        return report
    }

    private func optional(_ request: [UInt8], _ count: Int) async throws -> [UInt8]? {
        try await unless { try OBD.data(try await self.obd(request), of: Array(request.prefix(2)), count: count) }
    }
    /// A missing answer is information here, a lost connector is not.
    private func unless<T: Sendable>(_ job: () async throws -> T) async throws -> T? {
        do { return try await job() } catch let error as LinkError where !error.final { return nil }
    }
    private func codes(_ service: UInt8) async throws -> [Fault]? {
        try await unless { try OBD.faults(try await self.obd([service]), service: service) }
    }

    /// Erases stored codes, frozen values and readiness tests of the engine.
    public func clearOBD() async throws {
        try await startOBD()
        guard try await obd([4]).contains(where: { $0.first == 0x44 }) else { throw LinkError.refused }
    }
}

extension LinkError {
    /// The connector itself is gone or cannot do it: trying again is useless.
    public var final: Bool { [.unplugged, .power, .bluetoothOff, .bluetoothDenied, .proprietary, .notELM, .limited].contains(self) }
}
