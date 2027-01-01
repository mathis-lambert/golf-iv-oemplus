import Foundation

public struct Block: Equatable, Sendable {
    public let count: UInt8
    public let title: UInt8
    public let data: [UInt8]

    public init(_ count: UInt8, _ title: UInt8, _ data: [UInt8] = []) {
        self.count = count
        self.title = title
        self.data = data
    }
    public func encoded() throws -> [UInt8] {
        guard data.count <= 252 else { throw LinkError.malformed }
        return [UInt8(data.count + 3), count, title] + data + [3]
    }
    public static func parse(_ bytes: [UInt8]) throws -> Block {
        guard bytes.count >= 4, Int(bytes[0]) + 1 == bytes.count, bytes.last == 3 else {
            throw LinkError.malformed
        }
        return Block(bytes[1], bytes[2], Array(bytes.dropFirst(3).dropLast()))
    }
}

public protocol BlockLink: AnyObject {
    func receive() throws -> Block
    func send(_ block: Block) throws
}

/// KW1281 block titles.
public enum BlockTitle {
    public static let actuator: UInt8 = 0x04
    public static let clearFaults: UInt8 = 0x05
    public static let end: UInt8 = 0x06
    public static let readFaults: UInt8 = 0x07
    public static let acknowledge: UInt8 = 0x09
    public static let refuse: UInt8 = 0x0A
    public static let coding: UInt8 = 0x10
    static let basicZero: UInt8 = 0x11
    static let groupZero: UInt8 = 0x12
    public static let readAdaptation: UInt8 = 0x21
    public static let testAdaptation: UInt8 = 0x22
    public static let basicSetting: UInt8 = 0x28
    public static let readGroup: UInt8 = 0x29
    public static let saveAdaptation: UInt8 = 0x2A
    public static let login: UInt8 = 0x2B
    static let identity: UInt8 = 0x00
    /// Formulas and tables of a group, sent once. The values follow alone.
    static let header: UInt8 = 0x02
    static let values: UInt8 = 0xF4
    static let adaptation: UInt8 = 0xE6
    static let group: UInt8 = 0xE7
    static let actuatorName: UInt8 = 0xF5
    static let text: UInt8 = 0xF6
    static let faults: UInt8 = 0xFC

    /// Requests the app may send, with their exact payload length. Memory reads and writes are absent.
    static let requests: [UInt8: Int] = [
        identity: 0, actuator: 1, clearFaults: 0, end: 0, readFaults: 0, acknowledge: 0, coding: 4,
        basicZero: 0, groupZero: 0, basicSetting: 1,
        readAdaptation: 1, testAdaptation: 3, readGroup: 1, saveAdaptation: 6, login: 5,
    ]
}

public enum Keyword {
    /// Identity and fault memory, then the session ends.
    public static func read(_ module: Module, via link: BlockLink) throws -> Reading {
        let session = try KeywordSession(link)
        let faults: [Fault]?
        do { faults = try session.faults() } catch LinkError.refused { faults = nil }
        try session.end()
        return Reading(module, "KW1281", session, faults: faults)
    }
}

/// An open KW1281 session. Each side answers the other in turn, with one shared counter.
public final class KeywordSession: ControlUnit {
    private let link: BlockLink
    private var last: UInt8?
    public private(set) var trace = [String]()
    public private(set) var identity = ""
    public private(set) var coding: Int?
    public private(set) var workshop: Int?
    /// Coding and access codes carry the workshop code of the control unit: nothing is sent in its place when it is unknown.
    public var capabilities: Set<Capability> { Set(Capability.allCases).subtracting(workshop == nil ? [.coding, .login] : []) }
    private var testing = false

    public init(_ link: BlockLink) throws {
        self.link = link
        try identify(from: receive())
    }

    private func receive() throws -> Block {
        try Task.checkCancellation()
        let block = try link.receive()
        record("RX  ", block)
        if let last, block.count != last &+ 1 { throw LinkError.sequence }
        last = block.count
        return block
    }

    private func send(_ title: UInt8, _ data: [UInt8]) throws {
        let block = Block((last ?? 0) &+ 1, title, data)
        try link.send(block)
        record("TX  ", block)
        last = block.count
    }

    private func record(_ way: String, _ block: Block) {
        // Keep-alive pairs would bury the rest of a long session.
        guard let bytes = try? block.encoded() else { return }
        trace.append(way + bytes.hex)
        if trace.count > 400 { trace.removeFirst(100) }
    }

    /// A refusal leaves the session open.
    private func exchange(_ title: UInt8, _ data: [UInt8] = []) throws -> Block {
        try send(title, data)
        let block = try receive()
        guard block.title != BlockTitle.refuse else { throw LinkError.refused }
        return block
    }

    private func identify(from first: Block) throws {
        var block = first
        var names = [String]()
        for _ in 0..<24 {
            switch block.title {
            case BlockTitle.text:
                if block.data.first == 0 {
                    // Coding and workshop code share these bytes, the 17th bit of the second one sits in the first.
                    if block.data.count >= 5 {
                        let raw = Int(block.data[1]) << 8 | Int(block.data[2])
                        coding = raw >> 1
                        workshop = (raw & 1) << 16 | Int(block.data[3]) << 8 | Int(block.data[4])
                    }
                } else {
                    let printable = block.data.map { $0 & 127 }.map { (32...126).contains($0) ? $0 : 32 }
                    let name = String(decoding: printable, as: UTF8.self).trimmingCharacters(in: .whitespaces)
                    if !name.isEmpty { names.append(name) }
                }
            case BlockTitle.acknowledge:
                guard !names.isEmpty else { throw LinkError.malformed }
                // The name of the session stays that of its opening.
                if identity.isEmpty { identity = names.joined(separator: " · ") }
                return
            default: throw LinkError.unsupported
            }
            block = try exchange(BlockTitle.acknowledge)
        }
        throw LinkError.sequence
    }

    public func faults() throws -> [Fault] { try drain(exchange(BlockTitle.readFaults)) }

    private func drain(_ first: Block) throws -> [Fault] {
        var block = first
        var found = [Fault]()
        // An acknowledgement alone says nothing about the memory.
        guard block.title != BlockTitle.acknowledge else { throw LinkError.refused }
        for _ in 0..<64 {
            if block.title == BlockTitle.acknowledge { return found }
            guard block.title == BlockTitle.faults else { throw LinkError.unsupported }
            guard !block.data.isEmpty, block.data.count.isMultiple(of: 3) else { throw LinkError.malformed }
            for i in stride(from: 0, to: block.data.count, by: 3) {
                let fault = Fault(high: block.data[i], low: block.data[i + 1], status: block.data[i + 2])
                if fault.code != 65_535 { found.append(fault) }
            }
            block = try exchange(BlockTitle.acknowledge)
        }
        throw LinkError.sequence
    }

    public func clearFaults() throws -> [Fault] {
        let block = try exchange(BlockTitle.clearFaults)
        if block.title != BlockTitle.acknowledge { _ = try drain(block) }
        return try faults()
    }

    public func group(_ number: UInt8) throws -> [Measurement] {
        try number == 0 ? raw(BlockTitle.groupZero) : fields(BlockTitle.readGroup, number)
    }

    /// The setting runs as long as this same request is repeated.
    public func basic(_ group: UInt8) throws -> [Measurement] {
        try group == 0 ? raw(BlockTitle.basicZero) : fields(BlockTitle.basicSetting, group)
    }

    /// Group 000, ten bytes without formula.
    private func raw(_ title: UInt8) throws -> [Measurement] {
        let block = try exchange(title)
        guard block.title == BlockTitle.values else {
            throw block.title == BlockTitle.acknowledge ? LinkError.refused : LinkError.unsupported
        }
        return block.data.map(Measurement.init(raw:))
    }

    private func fields(_ title: UInt8, _ number: UInt8) throws -> [Measurement] {
        var block = try exchange(title, [number])
        if block.title == BlockTitle.header {
            headers[number] = try Measurement.Cell.decode(block.data)
            block = try exchange(title, [number])
        }
        switch block.title {
        case BlockTitle.group:
            // The exchange was sound, only its content is unknown.
            do { return try Measurement.decode(block.data) } catch LinkError.malformed { throw LinkError.unsupported }
        case BlockTitle.values:
            guard let cells = headers[number], cells.count == block.data.count else { throw LinkError.malformed }
            return zip(cells, block.data).map { $0.value($1) }
        // An empty group.
        case BlockTitle.acknowledge: throw LinkError.refused
        default: throw LinkError.unsupported
        }
    }
    private var headers = [UInt8: [Measurement.Cell]]()

    public func actuate() throws -> Int? {
        do {
            let block = try exchange(BlockTitle.actuator, [0])
            testing = block.title == BlockTitle.actuatorName
            guard testing else { return nil }
            guard block.data.count >= 2 else { throw LinkError.malformed }
            return Int(block.data[0]) << 8 | Int(block.data[1])
        } catch LinkError.refused { return nil }
    }
    /// KW1281 has no request to end an output test before the last one.
    public func stop() -> Bool { !testing }

    public func login(_ code: Int) throws {
        guard (0...65_535).contains(code) else { throw WriteError.range }
        let signature = try signature
        do {
            guard try exchange(BlockTitle.login, code.word + signature).title == BlockTitle.acknowledge else { throw LinkError.refused }
        } catch let error as LinkError where [.timeout, .unplugged].contains(error) {
            // Several control units hang up instead of refusing.
            throw LinkError.denied
        }
        // Some codes change the coding. Unknown until the next opening when the control unit does not repeat it.
        coding = nil
        do { try identify(from: exchange(BlockTitle.identity)) } catch LinkError.refused {} catch LinkError.unsupported {}
    }

    public func adaptation(_ channel: UInt8) throws -> Int {
        try value(exchange(BlockTitle.readAdaptation, [channel]), channel)
    }
    public func testAdaptation(_ channel: UInt8, _ value: Int) throws -> Int {
        try self.value(exchange(BlockTitle.testAdaptation, [channel] + value.word), channel)
    }
    public func saveAdaptation(_ channel: UInt8, _ value: Int) throws -> Int {
        try self.value(exchange(BlockTitle.saveAdaptation, [channel] + value.word + signature), channel)
    }
    private func value(_ block: Block, _ channel: UInt8) throws -> Int {
        guard block.title == BlockTitle.adaptation else { throw LinkError.unsupported }
        guard block.data.count >= 3, block.data[0] == channel else { throw LinkError.malformed }
        return Int(block.data[1]) << 8 | Int(block.data[2])
    }

    public func write(coding value: Int) throws {
        guard (0...32_767).contains(value) else { throw WriteError.range }
        guard let workshop else { throw WriteError.workshop }
        let raw = value << 1 | (workshop >> 16 & 1)
        // The control unit identifies itself again with the coding it has kept.
        try identify(from: exchange(BlockTitle.coding, raw.word + (workshop & 65_535).word))
    }

    /// The workshop code already stored in the control unit is written back.
    private var signature: [UInt8] {
        get throws {
            guard let workshop else { throw WriteError.workshop }
            return [UInt8(workshop >> 16 & 255)] + (workshop & 65_535).word
        }
    }

    public func pulse() throws {
        let kept = trace.count
        guard try exchange(BlockTitle.acknowledge).title == BlockTitle.acknowledge else { throw LinkError.sequence }
        if trace.count > kept { trace.removeLast(trace.count - kept) }
    }
    func end() throws { try send(BlockTitle.end, []) }
    public func close() { try? end() }
}

extension Int {
    /// Two bytes, high one first.
    var word: [UInt8] { [UInt8(self >> 8 & 255), UInt8(self & 255)] }
}
