import GolfCore
import Connectors
import Testing

private final class Fixture: BlockLink {
    var rx: [Block]
    var sent: [Block] = []
    init(_ rx: [Block]) { self.rx = rx }
    func receive() throws -> Block {
        guard !rx.isEmpty else { throw LinkError.unplugged }
        return rx.removeFirst()
    }
    func send(_ block: Block) throws { sent.append(block) }
}

@Test func wake() {
    for address in UInt8(0)...127 {
        let bits = KLine.bits(KLine.oddParity(address))
        #expect(bits.count == 10)
        #expect(bits.first == false && bits.last == true)
        #expect(bits[1...8].filter { $0 }.count % 2 == 1)
        for i in 0..<7 { #expect(bits[1 + i] == (address & (1 << i) != 0)) }
    }
}

@Test func block() throws {
    let b = Block(1, 246, [65, 66])
    let bytes = try b.encoded()
    #expect(bytes == [5, 1, 246, 65, 66, 3])
    #expect(try Block.parse(bytes) == b)
    for count in 0..<bytes.count {
        #expect(throws: LinkError.malformed) { try Block.parse(Array(bytes.prefix(count))) }
    }
    #expect(throws: LinkError.malformed) { try Block.parse([3, 1, 9, 0]) }
    #expect(throws: LinkError.malformed) { try Block(0, 0, Array(repeating: 1, count: 253)).encoded() }
}

@Test func sequence() throws {
    let f = Fixture([Block(255, 246, [65]), Block(1, 9), Block(3, 252, [3, 128, 35]), Block(5, 9)])
    let result = try Keyword.read(.comfort, via: f)
    #expect(result.faults == ["00896 · statut 23"])
    #expect(f.sent == [Block(0, 9), Block(2, 7), Block(4, 9), Block(6, 6)])
}
@Test func wrongCounter() {
    let f = Fixture([Block(1, 246, [65]), Block(4, 9)])
    #expect(throws: LinkError.sequence) { try Keyword.read(.cluster, via: f) }
}
@Test func interrupted() {
    let f = Fixture([Block(1, 246, [65])])
    #expect(throws: LinkError.unplugged) { try Keyword.read(.cluster, via: f) }
}
@Test func invalidFaults() {
    for body: [UInt8] in [[], [1], [2, 3]] {
        let f = Fixture([Block(1, 246, [65]), Block(3, 9), Block(5, 252, body)])
        #expect(throws: LinkError.malformed) { try Keyword.read(.cluster, via: f) }
    }
}
@Test func unknownFaults() throws {
    let f = Fixture([Block(1, 246, [65]), Block(3, 9), Block(5, 9)])
    #expect(try Keyword.read(.cluster, via: f).faults == nil)
}
@Test func iso14230() throws {
    let f = KWPFrame(1, 241, [26, 128])
    let bytes = try f.encoded()
    #expect(bytes == [130, 1, 241, 26, 128, 14])
    #expect(try KWPFrame.parse(bytes) == f)
    for i in bytes.indices {
        var changed = bytes
        changed[i] ^= 1
        #expect(throws: LinkError.malformed) { try KWPFrame.parse(changed) }
    }
}

private final class FakeTTY: KLineBytes {
    var tx = [UInt8]()
    var rx: [UInt8]
    init(_ bytes: [UInt8]) { rx = bytes }
    func byte(timeout: Int32) throws -> UInt8 {
        guard !rx.isEmpty else { throw LinkError.timeout }
        return rx.removeFirst()
    }
    func transmit(_ value: UInt8) { tx.append(value) }
    func transmit(_ frame: [UInt8], gap: UInt32) { tx += frame }
    func spacing(_ microseconds: UInt32) {}
    func discard() {}
}

@Test func wireAcknowledgements() throws {
    let port = FakeTTY([3, 5, 9, 3])
    let block = try KeywordWire(port).receive()
    #expect(block == Block(5, 9))
    #expect(port.tx == [252, 250, 246])
}
@Test func wrongAcknowledgement() {
    let port = FakeTTY([252, 8])
    #expect(throws: LinkError.sequence) { try KeywordWire(port).send(Block(1, 9)) }
    #expect(port.tx == [3, 1])
}

@Test func onlyKnownRequestsLeaveTheCable() {
    let allowed: Set<UInt8> = [0x00, 0x04, 0x05, 0x06, 0x07, 0x09, 0x10, 0x11, 0x12, 0x21, 0x22, 0x28, 0x29, 0x2A, 0x2B]
    let port = FakeTTY([])
    for command in UInt8.min...UInt8.max where !allowed.contains(command) {
        for length in 0..<8 {
            #expect(throws: LinkError.unsupported) {
                try KeywordWire(port).send(Block(0, command, [UInt8](repeating: 0, count: length)))
            }
        }
    }
    #expect(throws: LinkError.unsupported) { try KeywordWire(port).send(Block(0, 7, [1])) }
    #expect(port.tx.isEmpty)
}
@Test func airbagsAreNeverContacted() async {
    #expect(!Module.usb.contains(.airbags) && Module.airbags.allowed.isEmpty)
    #expect(Module.usb.count == Module.allCases.count - 1)
    let cable = KLineReader(path: "/dev/null")
    await #expect(throws: LinkError.unsupported) { try await cable.read(.airbags) }
    await #expect(throws: LinkError.unsupported) { try await cable.open(.airbags) }
    await #expect(throws: LinkError.unplugged) { try await cable.read(.cluster) }
    await #expect(throws: LinkError.closed) { try await cable.run { try $0.faults() } }
}
