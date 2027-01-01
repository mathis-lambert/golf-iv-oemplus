import Foundation
import GolfCore
import Testing

/// Records what the app sends, and answers with prepared blocks.
private final class Script: BlockLink {
    var replies: [(UInt8, [UInt8])]
    var sent = [Block]()
    private var count: UInt8 = 0
    init(_ replies: [(UInt8, [UInt8])]) {
        self.replies = [(0xF6, Array("1C0 959 799".utf8)), (0xF6, [0, 0x20, 0x03, 0x04, 0xD2]), (0x09, [])] + replies
    }
    func receive() throws -> Block {
        guard !replies.isEmpty else { throw LinkError.timeout }
        let next = replies.removeFirst()
        count &+= 1
        return Block(count, next.0, next.1)
    }
    func send(_ block: Block) throws {
        #expect(block.count == count &+ 1)
        count = block.count
        sent.append(block)
    }
    var last: [UInt8] { sent.last.map { [$0.title] + $0.data } ?? [] }
}

@Test func identityCarriesCodingAndWorkshopCode() throws {
    let session = try KeywordSession(Script([]))
    #expect(session.identity == "1C0 959 799")
    // 2003 hex is 4097 shifted left, plus the 17th bit of the workshop code.
    #expect(session.coding == 4_097 && session.workshop == 65_536 + 1_234)
}

@Test func writesUseTheDocumentedLayout() throws {
    let script = Script([
        (0xE6, [9, 0, 1]), (0xE6, [9, 0, 1]), (0x0A, []), (0xE7, [1, 50, 90, 5, 10, 188]), (0xF5, [2, 0x97]), (0x09, []),
        (0xF6, Array("1C0 959 799".utf8)), (0xF6, [0, 0x20, 0x01, 0x04, 0xD2]), (0x09, []),
    ])
    let session = try KeywordSession(script)
    #expect(try session.testAdaptation(9, 1) == 1)
    #expect(script.last == [0x22, 9, 0, 1])
    #expect(try session.saveAdaptation(9, 1) == 1)
    #expect(script.last == [0x2A, 9, 0, 1, 1, 0x04, 0xD2])
    #expect(throws: LinkError.refused) { try session.adaptation(40) }
    let fields = try session.group(1)
    #expect(fields.map(\.number) == [900, 88] && fields.map(\.unit) == ["tr/min", "°C"])
    #expect(try session.actuate() == 0x0297)
    #expect(try session.actuate() == nil)
    try session.write(coding: 4_096)
    #expect(script.sent.contains { [$0.title] + $0.data == [0x10, 0x20, 0x01, 0x04, 0xD2] })
    #expect(session.coding == 4_096)
}

@Test func demonstrationCarFollowsAWholeRepair() async throws {
    let car = DemoCar(pace: .zero)
    let before = try await car.read(.abs)
    #expect(before.codes?.map(\.code) == [290])
    _ = try await car.open(.abs)
    // The sensor is still broken, so the fault returns.
    #expect(try await car.run { try $0.clearFaults() }.count == 1)
    _ = try await car.open(.engine)
    #expect(try await car.run { try $0.faults() }.first?.sporadic == true)
    #expect(try await car.run { try $0.clearFaults() }.isEmpty)
    #expect(try await car.read(.engine).codes == [])
    await #expect(throws: LinkError.silent) { try await car.open(.navigation) }
    await #expect(throws: LinkError.closed) { try await car.run { try $0.pulse() } }
}

@Test func changesAreBackedUpVerifiedAndReversible() async throws {
    let car = DemoCar(pace: .zero)
    let info = try await car.open(.comfort)
    #expect(info.coding == 4_097)
    let changes: [Change] = [.adaptation(channel: 3, value: 1), .coding(4_096)]
    let backup = try await car.run { unit in
        let saved = try unit.backup(.comfort, for: changes, demo: true)
        for change in changes { try unit.apply(change, to: .comfort, expecting: info.identity) }
        return saved
    }
    #expect(backup.channels == [3: 0] && backup.coding == 4_097)
    let again = try await car.open(.comfort)
    #expect(again.coding == 4_096)
    try await car.run { unit in
        #expect(try unit.adaptation(3) == 1)
        for change in backup.changes { try unit.apply(change, to: .comfort, expecting: backup.identity) }
        #expect(try unit.adaptation(3) == 0 && unit.coding == 4_097)
        #expect(throws: WriteError.identity) { try unit.apply(.coding(1), to: .comfort, expecting: "other") }
        // Remote controls, mileage and brakes are out of reach.
        #expect(throws: WriteError.protected) { try unit.apply(.adaptation(channel: 0, value: 0), to: .comfort, expecting: info.identity) }
        #expect(throws: WriteError.protected) { try unit.apply(.adaptation(channel: 9, value: 1), to: .cluster, expecting: info.identity) }
        #expect(throws: WriteError.protected) { try unit.apply(.coding(1), to: .abs, expecting: info.identity) }
    }
    let data = try JSONEncoder().encode([backup])
    #expect(try JSONDecoder().decode([UnitBackup].self, from: data) == [backup])
}

@Test func adjustmentsReadAndWriteTheirOwnBit() throws {
    #expect(Set(Adjustment.catalog.map(\.id)).count == Adjustment.catalog.count)
    for item in Adjustment.catalog {
        #expect(item.module.allowed.contains(.adaptation))
        if case .channel(let number) = item.store { #expect(!item.module.protects(channel: number)) }
    }
    let belt = try #require(Adjustment.catalog.first { $0.id == "belt" })
    #expect(belt.current(coding: 5_142, channels: [:]) == 0)
    #expect(belt.change(to: 1, coding: 5_142) == .coding(7_142))
    #expect(belt.change(to: 1, coding: 7_142) == .coding(7_142))
    let driver = try #require(Adjustment.catalog.first { $0.id == "driverDoor" })
    #expect(driver.current(coding: 4_097, channels: [:]) == 0)
    #expect(driver.change(to: 1, coding: 4_097) == .coding(4_096))
    #expect(driver.change(to: 0, coding: 4_096) == .coding(4_097))
}

@Test func faultsExplainThemselves() throws {
    let boost = Fault(17_965, 0xA3)
    #expect(boost.standard == "P1557" && boost.sporadic && boost.entry?.zone == .turbo)
    #expect(Fault(16_485, 0).standard == "P0101" && Fault(290, 0x1E).standard == nil)
    #expect(Fault(text: boost.text) == boost && Fault(text: "SIM") == nil)
    #expect(Fault(text: "00896 · statut 23")?.code == 896)
}

@Test func reportsOfEarlierVersionsStillOpen() throws {
    let old = #"{"address":"46","name":"Système confort","transport":"KW1281","identity":"SIM-46","faults":["00896 · statut 23"],"trace":[]}"#
    let reading = try JSONDecoder().decode(Reading.self, from: Data(old.utf8))
    #expect(reading.module == .comfort && reading.codes == [Fault(896, 0x23)] && reading.coding == nil)
}

@Test func analysesReadTheDemonstrationEngine() async throws {
    let car = DemoCar(pace: .zero)
    await car.run(.road)
    _ = try await car.open(.engine)
    let manual = try #require(UnitLabels.candidates(UnitLabels.all, for: .engine, engine: "AJM", identity: "").first)
    let range = Analysis.range(for: manual, diesel: true)
    #expect(range.count == 5)
    for analysis in range {
        let fields = try await car.run { try $0.group(analysis.group) }
        #expect(fields.count == analysis.fields.count)
        for index in analysis.pair { #expect(fields[index].number != nil, "\(analysis.id)") }
    }
}

@Test func codingIsOnlyTouchedWhenItsShapeIsKnown() throws {
    let belt = try #require(Adjustment.catalog.first { $0.id == "belt" })
    #expect(belt.trusts(coding: 2_142))
    #expect(belt.trusts(coding: 5_142))
    // Eight thousand is no known option, 9 cylinders neither.
    #expect(!belt.trusts(coding: 8_142))
    #expect(!belt.trusts(coding: 2_192))
    #expect(!belt.trusts(coding: nil))
    let driver = try #require(Adjustment.catalog.first { $0.id == "driverDoor" })
    #expect(driver.trusts(coding: 4_097))
    #expect(driver.trusts(coding: 258) && !driver.trusts(coding: 260))
    let lock = try #require(Adjustment.catalog.first { $0.id == "autoLock" })
    #expect(lock.trusts(coding: nil))
}
