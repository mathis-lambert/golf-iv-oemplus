import Foundation
import GolfCore
import Testing

@testable import Connectors

/// Replays the text recorded on a Carly plugged in a Golf IV, contact on, engine off.
private actor Recorded: ELMTransport {
    var answers: [String: [String]]
    var sent = [String]()
    var opened = 0
    init(_ answers: [String: [String]] = [:]) {
        self.answers = [
            "ATI": ["ATI\r\nELM327 v1.4 v100 HEALTH FF FF\r\n\r\n"], "ATRV": ["ATRV\r\n11.95\r\n\r\n"],
            "0100": ["0100\r\nSEARCHING...\r\n41 00 98 3F 80 10 \r\n\r\n"], "0101": ["0101\r\n41 01 00 00 00 00 \r\n\r\n"],
            "010C": ["010C\r\n41 0C 00 00 \r\n\r\n"], "010D": ["010D\r\n41 0D 00 \r\n\r\n"], "0105": ["0105\r\n41 05 45 \r\n\r\n"],
            "010F": ["010F\r\n41 0F 35 \r\n\r\n"], "010B": ["010B\r\n41 0B 65 \r\n\r\n"], "0110": ["0110\r\n41 10 00 00 \r\n\r\n"],
            "0104": ["0104\r\n41 04 FF \r\n\r\n"], "0111": ["0111\r\n41 11 00 \r\n\r\n"], "011C": ["011C\r\n41 1C 05 \r\n\r\n"],
        ].merging(answers) { $1 }
    }
    func open() { opened += 1 }
    func close() {}
    func exchange(_ command: String, timeout: Duration) throws -> String {
        sent.append(command)
        if command.hasPrefix("AT"), answers[command] == nil { return command + "\r\nOK\r\n\r\n" }
        guard var list = answers[command] else { return command.isEmpty ? "" : command + "\r\nNO DATA\r\n\r\n" }
        let next = list.removeFirst()
        if !list.isEmpty { answers[command] = list }
        return next
    }
}

@Test func carlyGivesTheRecordedCheck() async throws {
    let wire = Recorded()
    let box = ELM327(wire)
    #expect(try await box.identify() == "ELM327 V1.4 V100 HEALTH FF FF")
    let report = try await box.checkup()
    #expect(report.voltage == 11.95)
    #expect(report.status?.lamp == false && report.status?.count == 0)
    #expect(report.values[.coolant] == 29 && report.values[.intake] == 13 && report.values[.pressure] == 101 && report.values[.rpm] == 0)
    // Services 03 and 07 said nothing. The counter vouches for the first one only.
    #expect(report.stored == [] && report.pending == nil && report.vin == nil && report.frozenBy == nil)
    // Nothing that writes or erases leaves for the car.
    #expect(await wire.sent.allSatisfy { !$0.hasPrefix("04") })
}

@Test func elmTextIsReadWhateverItsForm() throws {
    #expect(try ELMReply.messages("410C1F40\r\r", to: "010C") == [[0x41, 0x0C, 0x1F, 0x40]])
    #expect(try ELMReply.messages("BUS INIT: ...OK\r41 00 98 3F 80 10 \r", to: "0100") == [[0x41, 0, 0x98, 0x3F, 0x80, 0x10]])
    #expect(try ELMReply.messages("BUS INIT: OK 41 05 45", to: "0105") == [[0x41, 5, 0x45]])
    #expect(try ELMReply.messages("03\r43 04 03 15 57 00 00\r\n43 01 02 00 00 00 00", to: "03").count == 2)
    for (text, error): (String, LinkError) in [
        ("NO DATA", .timeout), ("BUS INIT: ...ERROR", .bus), ("UNABLE TO CONNECT", .bus), ("?", .unsupported), ("", .timeout),
        ("Health360", .proprietary), ("41 0C 1F <DATA ERROR", .malformed), ("BUFFER FULL", .malformed), ("41 0", .malformed), ("STOPPED", .malformed),
    ] { #expect(throws: error, "\(text)") { try ELMReply.messages(text, to: "010C") } }
    #expect(ELMReply.volts("ATRV\r\n12.4V\r\n") == 12.4 && ELMReply.volts("Health360") == nil)
}

@Test func elmNamesWhatIsWrong() async {
    await #expect(throws: LinkError.proprietary) { try await ELM327(Recorded(["ATE0": ["Health360\r\n\r\n"]])).checkup() }
    await #expect(throws: LinkError.notELM) { try await ELM327(Recorded(["ATI": ["HELLO\r\n"]])).identify() }
    let mute = Recorded(["0100": ["UNABLE TO CONNECT\r\n"]])
    await #expect(throws: LinkError.bus) { try await ELM327(mute).startOBD() }
    #expect(await mute.sent.filter { $0.hasPrefix("ATSP") } == ["ATSP3", "ATSP4", "ATSP5", "ATSP0"])
    let box = ELM327(Recorded())
    await #expect(throws: LinkError.limited) { try await box.open(.cluster) }
    await #expect(throws: LinkError.limited) { try await box.read(.engine) }
}

@Test func everyConnectorRecordsTheSameWay() async throws {
    actor Kept { var samples = [DriveSample](); func add(_ s: DriveSample) throws { samples.append(s); if samples.count == 2 { throw CancellationError() } } }
    let kept = Kept()
    await #expect(throws: CancellationError.self) {
        try await ELM327(Recorded()).record(Set(DriveSignal.allCases)) { try await kept.add($0) }
    }
    let first = try #require(await kept.samples.first)
    #expect(first.signals.count == 8 && first[.coolant] == 29 && first.valid)

    let demo = Kept()
    await #expect(throws: CancellationError.self) { try await DemoCar(pace: .zero).record([.rpm, .speed]) { try await demo.add($0) } }
    #expect(await demo.samples[0].signals == [.rpm, .speed])
}

@Test func demoCheckShowsAndErasesTheEngineFault() async throws {
    let car = DemoCar(pace: .zero)
    let before = try await car.checkup()
    #expect(before.faults.map(\.code) == [17_965] && before.frozenBy?.code == 17_965 && before.frozen[.speed] == 96)
    #expect(before.status?.lamp == true && before.status?.tests.contains { $0.title == "Recyclage des gaz" && $0.done } == true)
    try await car.clearOBD()
    #expect(try await car.checkup().faults.isEmpty)
    #expect(try await car.read(.engine).codes == [])
}

@Test func standardCodesMeetTheVolkswagenOnes() {
    #expect(OBD.number("p1557") == 17_965 && OBD.number("P0403") == 16_787 && OBD.number("U0100") == nil && OBD.number("P15") == nil)
    #expect(Fault(0x1C100, 35).label == "U0100")
    #expect(Fault(text: Fault(0x1C100, 35).text) == Fault(0x1C100, 35))
}

@Test func connectorsOnlyPromiseWhatTheyDo() {
    for kind in ConnectorKind.allCases {
        #expect(kind.features.isSuperset(of: [.drive, .checkup]))
        let address = kind == .wifi ? "192.168.0.10:35000" : kind == .kkl || kind == .serial ? "/dev/cu.none" : UUID().uuidString
        #expect(Connector(kind: kind, name: "x", address: address).link()?.features == kind.features)
    }
    #expect(NetworkELM(address: "192.168.0.10") == nil && NetworkELM(address: "a:0") == nil)
    var buffer = PromptBuffer()
    buffer.add("41 0C ".utf8)
    #expect(buffer.take() == nil)
    buffer.add("1F 40\r\r>".utf8)
    #expect(buffer.take() == "41 0C 1F 40\r\r" && buffer.bytes.isEmpty)
}

import CoreBluetooth

struct GattTests {
    @Test func swappedCharacteristicsStillWork() {
        #expect(Gatt.direct(.notify, .writeWithoutResponse) == (true, true))
        #expect(Gatt.direct(.write, .notify) == (false, true))
        #expect(!Gatt.direct(.read, .read).possible)
        #expect(Gatt.direct([.notify, .write], [.notify, .write]) == (true, true))
    }
}
