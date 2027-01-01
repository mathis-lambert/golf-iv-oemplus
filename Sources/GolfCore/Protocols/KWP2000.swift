import Foundation

/// ISO 14230 session with a Volkswagen control unit.
/// Output tests, basic settings and adaptation follow routines published for one family of control units:
/// they are offered only when this very control unit confirms that it knows them.
public final class KWP2000: ControlUnit {
    private static let tester: UInt8 = 0xF1

    private let port: any KLineBytes
    private let module: Module
    private var address: UInt8
    private var diagnosing = false
    /// Routine left open: output tests, adaptation or a basic setting.
    private var routine: [UInt8]?
    private var tested = Set<Int>()
    public private(set) var trace = [String]()
    public private(set) var identity = ""
    public private(set) var coding: Int?
    public private(set) var workshop: Int?
    /// Six bytes of the last workshop, given back unchanged with every value saved.
    private var signature: [UInt8]?
    public private(set) var capabilities: Set<Capability> = [.faults, .groups]

    /// Some control units are woken at one address and answer at another.
    static func targets(_ module: Module) -> [UInt8] {
        switch module {
        case .engine: [0x01, 0x10, 0x11]
        case .abs: [0x03, 0x28]
        default: [module.rawValue]
        }
    }

    /// Everything the app may send. Programming sessions, downloads, memory reads and writes are absent.
    static let requests: [[UInt8]] = [
        [0x10, 0x89], [0x1A, 0x9B], [0x18, 0x02, 0xFF, 0x00], [0x14, 0xFF, 0x00], [0x21], [0x3E], [0x82],
        [0x31, 0xB8, 0x00], [0x31, 0xB8, 0x01, 0x02], [0x31, 0xB8, 0x01, 0x03], [0x31, 0xB9, 0x01, 0x02], [0x31, 0xB9, 0x01, 0x03],
        [0x31, 0xBA, 0x00], [0x31, 0xBA, 0x01, 0x02], [0x31, 0xBA, 0x01, 0x03], [0x31, 0xBB, 0x01, 0x03],
        [0x32, 0xB8, 0x00], [0x32, 0xB8, 0x01, 0x02], [0x32, 0xB8, 0x01, 0x03],
    ]

    public init(_ port: any KLineBytes, module: Module) throws {
        self.port = port
        self.module = module
        address = module.rawValue
        var answer: [UInt8]?
        for target in Self.targets(module) where answer == nil {
            address = target
            do { answer = try request([0x1A, 0x9B]) } catch LinkError.timeout where target != Self.targets(module).last {}
        }
        guard let answer else { throw LinkError.timeout }
        try identify(Array(answer.dropFirst()))
    }

    /// The routines are published for the EDC16 alone: engine answering at address 10h, with the identity of that family.
    /// Asked once its page opens, never during a scan.
    public func probe() {
        guard module == .engine, address == 0x10, signature != nil else { return }
        diagnose()
        do {
            _ = try request([0x31, 0xB8, 0x00, 0x00])
            capabilities.formUnion([.actuators, .basic])
            capabilities.insert(.adaptation)
        } catch {}
    }

    /// Reference, software, coding and workshop sit at fixed places. Any other layout is shown as text, without a coding.
    private func identify(_ bytes: [UInt8]) throws {
        func text(_ part: some Sequence<UInt8>) -> String {
            String(decoding: part.map { (33...126).contains($0) ? $0 : 32 }, as: UTF8.self).split(separator: " ").joined(separator: " ")
        }
        if bytes.count >= 27, bytes[17] == 3 {
            identity = [text(bytes[1...12]), text(bytes[13...16]), text(bytes[27...])].filter { !$0.isEmpty }.joined(separator: " ")
            coding = Int(bytes[18]) << 16 | Int(bytes[19]) << 8 | Int(bytes[20])
            signature = Array(bytes[21...26])
            workshop = (Int(bytes[24] & 1) << 16) | Int(bytes[25]) << 8 | Int(bytes[26])
        } else { identity = text(bytes.dropFirst()) }
        guard !identity.isEmpty else { throw LinkError.malformed }
    }

    /// Identity and fault memory, then the session ends.
    public static func read(_ module: Module, via port: any KLineBytes) throws -> Reading {
        let session = try KWP2000(port, module: module)
        let faults: [Fault]?
        do { faults = try session.faults() } catch LinkError.refused { faults = nil }
        session.close()
        return Reading(module, "KWP2000", session, faults: faults)
    }

    /// Volkswagen session. Some control units hide their measuring blocks without it, others do not know it.
    private func diagnose() {
        guard !diagnosing else { return }
        diagnosing = true
        do { _ = try request([0x10, 0x89]) } catch {}
    }

    public func faults() throws -> [Fault] {
        leave()
        diagnose()
        let answer = try request([0x18, 0x02, 0xFF, 0x00])
        // Some control units leave out the number of codes.
        let start = answer.count >= 2 && answer.count == 2 + Int(answer[1]) * 3 ? 2 : 1
        guard answer.count >= 2 || start == 1, (answer.count - start).isMultiple(of: 3) else { throw LinkError.malformed }
        return stride(from: start, to: answer.count, by: 3).map { i in
            let code = Int(answer[i]) << 8 | Int(answer[i + 1])
            // Confirmed and stored together mean present now.
            let present = answer[i + 2] & 0x60 == 0x60
            // The four symptoms of the standard, in the terms of KW1281. Others stay silent.
            let symptom: UInt8 = [1: 18, 2: 19, 4: 3, 8: 27][answer[i + 2] & 0x0F] ?? 35
            let status = present ? symptom : 0x80 | symptom
            // Engine codes under 2000h are the public P codes written in hexadecimal.
            if module == .engine, code < 0x2000 { return OBD.fault(answer[i], answer[i + 1], pending: !present) }
            return Fault(code, status)
        }
    }

    public func clearFaults() throws -> [Fault] {
        leave()
        diagnose()
        _ = try request([0x14, 0xFF, 0x00])
        return try faults()
    }

    public func group(_ number: UInt8) throws -> [Measurement] {
        leave()
        diagnose()
        let answer = try request([0x21, number])
        guard answer.count >= 5, answer[1] == number else { throw LinkError.malformed }
        return try fields(answer.dropFirst(2))
    }
    /// Cells of three bytes, the unused ones at the end are padding.
    private func fields(_ bytes: ArraySlice<UInt8>) throws -> [Measurement] {
        var cells = Array(bytes.prefix(bytes.count / 3 * 3))
        while cells.count > 3, cells.suffix(3).elementsEqual([0x25, 0, 0]) { cells.removeLast(3) }
        do { return try Measurement.decode(cells) } catch LinkError.malformed { throw LinkError.unsupported }
    }

    // MARK: Routines

    private func enter(_ selector: [UInt8]) throws {
        guard routine != selector else { return }
        leave()
        diagnose()
        // Noted first: when the answer is lost, the routine may well be running.
        routine = selector
        do { _ = try request([0x31, 0xB8] + selector) } catch LinkError.refused {
            routine = nil
            throw LinkError.refused
        }
    }
    /// Always sent before anything else is started, and when the session ends.
    private func leave() {
        guard let routine else { return }
        self.routine = nil
        _ = try? request([0x32, 0xB8] + routine)
    }

    public func actuate() throws -> Int? {
        guard capabilities.contains(.actuators) else { throw LinkError.unsupported }
        let tests: [UInt8] = [1, 2]
        if routine != tests {
            tested = []
            try enter(tests)
        } else {
            // The same request stops the output that is running and shows the next one.
            _ = try request([0x31, 0xB9] + tests)
        }
        let answer = try request([0x31, 0xBA] + tests)
        guard answer.count >= 8, answer[4 + 1] == 3 else { leave(); return nil }
        let code = Int(answer[6]) << 8 | Int(answer[7])
        guard code != 0x04AB, tested.insert(code).inserted else { leave(); return nil }
        _ = try request([0x31, 0xB9] + tests)
        return code
    }

    public func basic(_ group: UInt8) throws -> [Measurement] {
        guard capabilities.contains(.basic), group > 0 else { throw LinkError.unsupported }
        try enter([0, group])
        let answer = try request([0x31, 0xBA, 0, group])
        guard answer.count >= 8, answer[2] == 0, answer[3] == group else { throw LinkError.malformed }
        return try fields(answer.dropFirst(5))
    }
    public func stop() -> Bool { leave(); return true }
    public func giveUp() { close() }

    public func adaptation(_ channel: UInt8) throws -> Int {
        guard capabilities.contains(.adaptation) else { throw LinkError.unsupported }
        try enter([1, 3])
        _ = try request([0x31, 0xB9, 1, 3, channel])
        return try adapted()
    }
    private func adapted() throws -> Int {
        let answer = try request([0x31, 0xBA, 1, 3])
        guard answer.count >= 8, answer[5] == 3 else { throw LinkError.refused }
        return Int(answer[6]) << 8 | Int(answer[7])
    }
    public func testAdaptation(_ channel: UInt8, _ value: Int) throws -> Int {
        _ = try adaptation(channel)
        _ = try request([0x31, 0xB9, 1, 3] + value.word)
        return try adapted()
    }
    public func saveAdaptation(_ channel: UInt8, _ value: Int) throws -> Int {
        guard let signature else { throw LinkError.unsupported }
        guard routine == [1, 3] else { throw LinkError.sequence }
        _ = try request([0x31, 0xBB, 1, 3] + value.word + signature)
        leave()
        return value
    }

    // MARK: Line

    public func pulse() throws {
        let kept = trace.count
        // A refusal is an answer too.
        do { _ = try request([0x3E]) } catch LinkError.refused {}
        if trace.count > kept { trace.removeLast(trace.count - kept) }
    }

    /// A lost goodbye only lets the session expire.
    public func close() {
        leave()
        _ = try? request([0x82])
    }

    private func request(_ payload: [UInt8]) throws -> [UInt8] {
        guard Self.requests.contains(where: payload.starts) else { throw LinkError.unsupported }
        try Task.checkCancellation()
        let frame = try KWPFrame(address, Self.tester, payload).encoded()
        var busy = 0
        while true {
            port.spacing(KLineTiming.request)
            try port.transmit(frame, gap: KLineTiming.requestByte)
            record("TX  " + frame.hex)
            var timeout: Int32 = 1000
            var again = false
            for _ in 0..<10 {
                let answer = try receive(timeout: timeout)
                guard let service = answer.first else { throw LinkError.malformed }
                guard service == 0x7F else {
                    guard service == payload[0] | 0x40 else { throw LinkError.sequence }
                    return answer
                }
                guard answer.count == 3, answer[1] == payload[0] else { throw LinkError.malformed }
                // 78h means the answer is being prepared, 21h and 23h ask to come back later.
                if answer[2] == 0x78 { timeout = 5000; continue }
                guard [0x21, 0x23].contains(answer[2]), busy < 5 else { throw LinkError.refused }
                again = true
                break
            }
            guard again else { throw LinkError.timeout }
            busy += 1
            port.spacing(300_000)
        }
    }

    private func receive(timeout: Int32) throws -> [UInt8] {
        var bytes = [try port.byte(timeout: timeout)]
        func next() throws { bytes.append(try port.byte(timeout: KLineTiming.responseByte)) }
        for _ in 0..<2 { try next() }
        var length = Int(bytes[0] & 63)
        if length == 0 {
            try next()
            length = Int(bytes[3])
        }
        for _ in 0...length { try next() }
        record("RX  " + bytes.hex)
        let frame = try KWPFrame.parse(bytes)
        guard frame.target == Self.tester, frame.source == address else { throw LinkError.sequence }
        return frame.payload
    }

    private func record(_ line: String) {
        trace.append(line)
        if trace.count > 400 { trace.removeFirst(100) }
    }
}
