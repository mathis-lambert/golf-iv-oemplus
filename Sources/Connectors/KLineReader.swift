import Dispatch
import Foundation
import GolfCore

/// One KKL cable. Blocking serial work stays on its own queue, and cancelling the task stops it.
public actor KLineReader: CarLink {
    private let queue = DispatchSerialQueue(label: "fr.golfiv.kline", qos: .userInteractive)
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
    private let path: String
    private var line: Serial?
    private var unit: (any ControlUnit)?
    private var heart: Task<Void, Never>?
    private var generic: OBDLine?
    private var activity: NSObjectProtocol?

    public init(path: String) { self.path = path }

    /// Identity and fault memory.
    public func read(_ module: Module) async throws -> Reading {
        guard Module.usb.contains(module) else { throw LinkError.unsupported }
        let activity = begin("Lecture d’un calculateur")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        await close()
        try await settle()
        let port = try connect()
        // Cut short, the control unit still believes in its session.
        var clean = false
        defer { if !clean { unsettled = .now } }
        do {
            let reading = try session(module, port)
            clean = true
            return reading
        } catch LinkError.silent {
            clean = true
            throw LinkError.silent
        } catch let error as LinkError where [.timeout, .malformed, .sequence, .echo].contains(error) {
            // The first session must expire before the control unit accepts another one.
            port.spacing(KLineTiming.expiry)
            let reading = try session(module, port)
            clean = true
            return reading
        }
    }

    /// Set when a session ended without a goodbye. Nothing is woken before it has expired.
    private var unsettled: ContinuousClock.Instant?
    private func settle() async throws {
        guard let since = unsettled else { return }
        try await Task.sleep(until: since.advanced(by: .microseconds(Int(KLineTiming.expiry))), clock: .continuous)
        unsettled = nil
    }

    /// Most control units want the address with an odd parity bit, a few without it.
    private func wake(_ module: Module, _ port: Serial) throws -> (kind: KLineProtocol, baud: Int) {
        let odd = KLine.oddParity(module.rawValue)
        do { return try KLine.open(port, address: odd, rates: module.rates) } catch LinkError.silent where odd != module.rawValue {
            port.spacing(KLineTiming.idle * 2)
            return try KLine.open(port, address: module.rawValue, rates: module.rates)
        }
    }

    private func session(_ module: Module, _ port: Serial) throws -> Reading {
        let link = try wake(module, port)
        let unit = try start(module, port, link.kind)
        let faults: [Fault]?
        do { faults = try unit.faults() } catch LinkError.refused { faults = nil }
        unit.close()
        return Reading(module, link.kind.title + " · \(link.baud) bauds", unit, faults: faults)
    }

    private func start(_ module: Module, _ port: Serial, _ kind: KLineProtocol) throws -> any ControlUnit {
        switch kind {
        case .keyword1281: try KeywordSession(KeywordWire(port))
        case .keyword2000: try KWP2000(port, module: module)
        case .iso9141: throw LinkError.unsupported
        }
    }

    /// Opens a session and keeps it alive until `close`.
    public func open(_ module: Module) async throws -> UnitInfo {
        guard Module.usb.contains(module) else { throw LinkError.unsupported }
        let previous = unit != nil
        await close()
        try await settle()
        let port = try connect()
        if previous { port.spacing(KLineTiming.idle * 2) }
        let link = try wake(module, port)
        let session: any ControlUnit
        do { session = try start(module, port, link.kind) } catch {
            unsettled = .now
            throw error
        }
        (session as? KWP2000)?.probe()
        line = port
        unit = session
        heart = Task { [weak self] in
            let activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .latencyCritical], reason: "Session de diagnostic")
            defer { ProcessInfo.processInfo.endActivity(activity) }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled, let self, await self.beat() else { return }
            }
        }
        return session.info(module, transport: link.kind.title + " · \(link.baud) bauds")
    }

    /// A control unit that hears nothing closes the session.
    private func beat() -> Bool {
        guard let unit else { return false }
        do { try unit.pulse(); return true } catch {
            lose(error)
            return false
        }
    }

    public func run<T: Sendable>(_ job: @Sendable (any ControlUnit) throws -> T) async throws -> T {
        guard let unit else { throw LinkError.closed }
        do {
            return try job(unit)
        } catch let error as LinkError where [.refused, .unsupported].contains(error) {
            throw error
        } catch let error as WriteError {
            throw error
        } catch {
            lose(error)
            throw error
        }
    }

    /// Goodbyes leave from a task of their own: the caller may already be cancelled, and nothing would be sent.
    public func close() async { await Task { self.drop() }.value }

    /// The session can no longer be trusted. A routine that may still run is stopped all the same.
    private func lose(_ error: any Error) {
        if (error as? LinkError) != .unplugged { unit?.giveUp() }
        unsettled = .now
        forget()
    }

    private func drop() {
        unit?.close()
        forget()
    }
    private func forget() {
        heart?.cancel()
        heart = nil
        unit = nil
        // Generic diagnosis has no goodbye either.
        if generic != nil { unsettled = .now }
        generic = nil
        line = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    public nonisolated var features: Set<Feature> { ConnectorKind.kkl.features }

    public func identify() throws -> String {
        guard unit == nil, generic == nil else { return "Câble KKL" }
        _ = try connect()
        return "Câble KKL"
    }

    /// Generic diagnosis of the engine, woken at address 33.
    public func startOBD() async throws {
        // The engine that still answers is not woken again.
        if let generic, (try? generic.ask([1, 0])) != nil { return }
        await close()
        try await settle()
        let port = try connect()
        let link = try KLine.open(port, address: KLine.obd, rates: [10_400])
        generic = try OBDLine(port, kind: link.kind)
        line = port
        activity = begin("Diagnostic du moteur")
        // The engine closes a session that stays silent for five seconds.
        heart = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled, let self, await self.murmur() else { return }
            }
        }
    }
    private func murmur() -> Bool {
        guard let generic else { return false }
        do { _ = try generic.ask([1, 0]); return true } catch { return true }
    }

    public func obd(_ request: [UInt8]) throws -> [[UInt8]] {
        guard let generic else { throw LinkError.closed }
        do { return try generic.ask(request) } catch LinkError.unplugged {
            forget()
            throw LinkError.unplugged
        }
    }

    private func connect() throws -> Serial {
        guard Ports.available().contains(path) else { throw LinkError.unplugged }
        let port = try Serial(path)
        try port.checkEcho()
        return port
    }

    /// Timer coalescing would break the 5 baud address and the gaps between bytes.
    private func begin(_ reason: String) -> NSObjectProtocol {
        ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: reason)
    }
}
