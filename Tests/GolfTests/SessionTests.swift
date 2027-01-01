import Foundation
import Testing

@testable import GolfCore

/// A KWP2000 control unit that knows the published routines, or refuses them.
private final class Routine: KLineBytes {
    var out = [UInt8](), sent = [[UInt8]]()
    let address: UInt8, routines: Bool
    var channel: UInt8 = 0, tried: Int?, shown = 0
    var channels = [UInt8(4): 100]
    let outputs = [0x0101, 0x0102]
    var signature = [UInt8]()
    init(address: UInt8 = 0x10, routines: Bool = true) { self.address = address; self.routines = routines }
    func spacing(_ microseconds: UInt32) {}
    func discard() {}
    func transmit(_ value: UInt8) {}
    func byte(timeout: Int32) throws -> UInt8 {
        guard !out.isEmpty else { throw LinkError.timeout }
        return out.removeFirst()
    }
    func transmit(_ frame: [UInt8], gap: UInt32) throws {
        let request = try KWPFrame.parse(frame)
        guard request.target == address else { return }
        sent.append(request.payload)
        out = try KWPFrame(0xF1, address, reply(request.payload)).encoded()
    }
    private func reply(_ p: [UInt8]) -> [UInt8] {
        switch p {
        case [0x1A, 0x9B]:
            return [0x5A, 0x9B] + Array("038906012AB ".utf8) + Array("1234".utf8) + [3, 0, 0, 2] + [0x78, 0x90, 0x32, 0xB2, 0xB2, 0x6E] + Array("TDI".utf8)
        case [0x10, 0x89], [0x82]: return [p[0] | 0x40]
        case [0x18, 2, 0xFF, 0]: return [0x58, 0]
        case _ where p[0] == 0x31 && !routines: return [0x7F, 0x31, 0x11]
        case [0x31, 0xB8, 1, 2]: shown = 0; return [0x71, 0xB8]
        case [0x31, 0xB9, 1, 2]: shown += 1; return [0x71, 0xB9]
        case [0x31, 0xBA, 1, 2]:
            let code = shown / 2 < outputs.count ? outputs[shown / 2] : 0x04AB
            return [0x71, 0xBA, 1, 2, 0, 3] + code.word
        case [0x31, 0xBA, 1, 3]: return [0x71, 0xBA, 1, 3, 0, 3] + (tried ?? channels[channel] ?? 0).word
        case _ where p.starts(with: [0x31, 0xB9, 1, 3]) && p.count == 5:
            tried = nil
            channel = p[4]
            return channels[channel] == nil ? [0x7F, 0x31, 0x31] : [0x71, 0xB9]
        case _ where p.starts(with: [0x31, 0xB9, 1, 3]) && p.count == 6: tried = Int(p[4]) << 8 | Int(p[5]); return [0x71, 0xB9]
        case _ where p.starts(with: [0x31, 0xBB, 1, 3]) && p.count == 12:
            channels[channel] = Int(p[4]) << 8 | Int(p[5])
            signature = Array(p.suffix(6))
            return [0x71, 0xBB]
        case _ where p.starts(with: [0x31, 0xBA, 0]): return [0x71, 0xBA, 0, p[3], 1, 1, 50, 100, 0x25, 0, 0]
        case _ where p[0] == 0x31 || p[0] == 0x32: return [p[0] | 0x40, p[1]]
        default: return [0x7F, p[0], 0x11]
        }
    }
}

@Test func keyword2000OffersOnlyWhatTheUnitConfirms() throws {
    let bare = try KWP2000(Routine(routines: false), module: .engine)
    bare.probe()
    #expect(bare.capabilities == [.faults, .groups])
    #expect(throws: LinkError.unsupported) { try bare.actuate() }
    #expect(throws: LinkError.unsupported) { try bare.adaptation(4) }
    #expect(throws: LinkError.unsupported) { try bare.write(coding: 1) }

    let wire = Routine()
    let unit = try KWP2000(wire, module: .engine)
    // A scan stops here: nothing is started before the page asks for it.
    #expect(unit.capabilities == [.faults, .groups] && !wire.sent.contains { $0[0] == 0x31 })
    unit.probe()
    #expect(unit.identity == "038906012AB 1234 TDI" && unit.coding == 2 && unit.workshop == 45_678)
    #expect(unit.capabilities == [.faults, .groups, .actuators, .basic, .adaptation])
    #expect(try unit.actuate() == 0x0101)
    #expect(try unit.actuate() == 0x0102)
    #expect(try unit.actuate() == nil)
    #expect(wire.sent.last == [0x32, 0xB8, 1, 2])
    let cells = try unit.basic(11)
    #expect(cells.count == 1 && cells[0].number == 1_000)
    #expect(unit.stop())
    #expect(wire.sent.last == [0x32, 0xB8, 0, 11])
    try unit.apply(.adaptation(channel: 4, value: 120), to: .engine, expecting: unit.identity)
    #expect(wire.channels[4] == 120 && wire.signature == [0x78, 0x90, 0x32, 0xB2, 0xB2, 0x6E])
    #expect(throws: LinkError.refused) { try unit.adaptation(9) }
    // A routine never stays open behind the app.
    unit.close()
    #expect(wire.sent.suffix(2) == [[0x32, 0xB8, 1, 3], [0x82]])
}

@Test func brakesAnswerAtAnotherAddress() throws {
    let wire = Routine(address: 0x28)
    let unit = try KWP2000(wire, module: .abs)
    unit.probe()
    #expect(try unit.faults().isEmpty)
    // Nothing beyond reading is even asked to the brakes.
    #expect(unit.capabilities == [.faults, .groups] && !wire.sent.contains { $0[0] == 0x31 })
}

private final class Script: BlockLink {
    var replies: [Block], sent = [Block]()
    init(_ replies: [Block]) { self.replies = replies }
    func receive() throws -> Block { guard !replies.isEmpty else { throw LinkError.timeout }; return replies.removeFirst() }
    func send(_ block: Block) { sent.append(block) }
}

@Test func basicSettingsAndNewerGroups() throws {
    var table = [UInt8](repeating: 0, count: 17)
    for i in 0...16 { table[i] = UInt8(i * 10) }
    let header: [UInt8] = [0x8B, 25, 17] + table + [0x07, 100, 0] + [0x8D, 0, 7] + Array("OFF".utf8) + [3] + Array("ON ".utf8)
    let link = Script([
        Block(1, 0xF6, [65]), Block(3, 0xF6, [0, 0, 14, 0, 9]), Block(5, 9), Block(7, 0xE7, [1, 50, 90]), Block(9, 0x02, header), Block(11, 0xF4, [0x18, 50, 1]),
        Block(13, 0xF4, [0, 100, 0]), Block(15, 0xF4, [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]), Block(17, 9), Block(19, 0x0A),
    ])
    let unit = try KeywordSession(link)
    #expect(try unit.basic(3).first?.number == 900)
    let first = try unit.group(2)
    #expect(first.map(\.number) == [375, 50, nil] && first[2].text == "ON")
    // The header is sent once.
    #expect(try unit.group(2).map(\.text) == ["0", "100", "OFF"])
    #expect(try unit.group(0).map(\.text) == (1...10).map(String.init))
    #expect(throws: LinkError.refused) { try unit.basic(99) }
    #expect(throws: LinkError.refused) { try unit.basic(98) }
    #expect(link.sent.map(\.title) == [9, 9, 0x28, 0x29, 0x29, 0x29, 0x12, 0x28, 0x28])
    // The control unit hangs up on a wrong code.
    #expect(throws: LinkError.denied) { try unit.login(12_345) }
    #expect(!Module.cluster.allowed.contains(.basic) && !Module.abs.allowed.contains(.basic))
}
