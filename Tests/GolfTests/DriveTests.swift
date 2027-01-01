import Foundation
import GolfCore
import Testing

private final class RecordedKLine: KLineBytes {
    var replies: [UInt8]
    var sent: [UInt8] = []
    var waits: [UInt32] = []
    var gaps: [UInt32] = []
    var discards = 0
    init(_ replies: [UInt8] = []) { self.replies = replies }
    func spacing(_ microseconds: UInt32) { waits.append(microseconds) }
    /// Answers are written ahead: a silence only throws away what follows a request.
    func discard() { discards += 1; if heard { replies = []; heard = false } }
    private var heard = false
    func transmit(_ value: UInt8) { sent.append(value) }
    func transmit(_ frame: [UInt8], gap: UInt32) { sent += frame; gaps.append(gap) }
    func byte(timeout: Int32) throws -> UInt8 {
        guard !replies.isEmpty else { throw LinkError.timeout }
        heard = true
        return replies.removeFirst()
    }
    func reply(_ bytes: [UInt8], address: UInt8 = 0x10) {
        let data = [0x48, 0x6B, address] + bytes
        replies += data + [data.reduce(0, &+)]
        heard = false
    }
}

@Test func genericReadSession() throws {
    #expect(KLine.bits(KLine.obd) == [false, true, true, false, false, true, true, false, false, true])
    let wire = RecordedKLine()
    let engine = try OBDLine(wire, kind: .iso9141)
    wire.reply([0x41, 0x00, 0x98, 0x3F, 0x80, 0x10])
    let pids = try OBD.supported(engine.ask([1, 0]))
    #expect(wire.sent == [0x68, 0x6A, 0xF1, 0x01, 0x00, 0xC4])
    #expect(wire.discards == 1 && wire.gaps == [5_000])
    #expect(DriveSignal.allCases.filter { $0.pid.map(pids.contains) == true }.count == 8)
    for (signal, bytes, expected): (DriveSignal, [UInt8], Double) in [
        (.rpm, [0x1F, 0x40], 2000), (.speed, [68], 68), (.intake, [0x35], 13),
        (.pressure, [0x65], 101), (.coolant, [0x45], 29), (.flow, [0x01, 0x67], 3.59),
        (.load, [255], 100), (.throttle, [0], 0),
    ] {
        wire.reply([0x41, signal.pid!] + bytes)
        let answer = try OBD.data(engine.ask([1, signal.pid!]), of: [1, signal.pid!], count: bytes.count)
        #expect(try signal.decode(answer) == expected)
    }
    #expect(wire.sent.count == 54)
}

@Test func laterEnginesSpeakKeyword2000() throws {
    let wire = RecordedKLine()
    let engine = try OBDLine(wire, kind: .keyword2000)
    let body: [UInt8] = [0x83, 0xF1, 0x11, 0x41, 0x05, 0x45]
    wire.replies = body + [body.reduce(0, &+)]
    #expect(try engine.ask([1, 5]) == [[0x41, 0x05, 0x45]])
    #expect(wire.sent == [0xC2, 0x33, 0xF1, 1, 5, 0xEC])
    #expect(throws: LinkError.unsupported) { try OBDLine(wire, kind: .keyword1281) }
}

@Test func messagesOfUnknownLengthEndWithASilence() throws {
    let wire = RecordedKLine()
    let engine = try OBDLine(wire, kind: .iso9141)
    wire.reply([0x43, 0x04, 0x03, 0x15, 0x57, 0, 0])
    wire.reply([0x43, 0x01, 0x02, 0, 0, 0, 0])
    let faults = try OBD.faults(engine.ask([3]), service: 3)
    #expect(faults.map(\.code) == [16_787, 17_965, 16_486])
    #expect(faults.map(\.standard) == ["P0403", "P1557", "P0102"])
    wire.reply([0x44])
    #expect(try engine.ask([4]) == [[0x44]])
}

@Test func failClosedOnInvalidOBDFrames() throws {
    let wire = RecordedKLine()
    let engine = try OBDLine(wire, kind: .iso9141)
    wire.reply([0x41, 0x0C, 0x00, 0x01])
    wire.replies[7] ^= 0x10
    #expect(throws: LinkError.malformed) { try engine.ask([1, 12]) }
    #expect(wire.discards == 2)
    wire.reply([0x41, 0x0C, 0x00, 0x01])
    #expect(try engine.ask([1, 12]).count == 1)
    wire.reply([0x41, 0x0C, 0x00, 0x01], address: 0x11)
    #expect(throws: LinkError.sequence) { try engine.ask([1, 12]) }
    wire.replies = []
    #expect(throws: LinkError.timeout) { try engine.ask([1, 12]) }
    #expect(throws: LinkError.malformed) { try OBD.data([[0x41, 0x0C, 0]], of: [1, 12], count: 2) }
    #expect(throws: LinkError.unsupported) { try OBD.data([[0x41, 0x0D, 0]], of: [1, 12], count: 1) }
}

@Test func driveJournalRecoversInterruptedSession() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let archive = DriveArchive(directory: folder)
    let header = DriveHeader(simulation: nil)
    let output = try archive.begin(header)
    let record = DriveSample(second: 0, values: [.rpm: 810, .coolant: 35])
    try output.write(contentsOf: DriveArchive.line(.sample(record)))
    try output.write(contentsOf: DriveArchive.line(.marker(0, "Mesure 1")))
    try output.write(contentsOf: Data("{\"sample\":".utf8))
    try output.close()
    let file = archive.url(header.id)
    try DriveArchive.validate(file: file)
    #expect(try archive.index().headers.map(\.id) == [header.id])
    let read = try DriveArchive.read(file: file)
    #expect(!read.complete)
    #expect(read.marks[0] == "Mesure 1")
    #expect(read.samples == [record])
    #expect(read.csv.contains("810.00,,35.00,,,,,,,"))
    let imported = DriveArchive(directory: folder.appending(path: "copy"))
    let restored = try imported.saveImported(file)
    #expect(restored.samples == read.samples)
    #expect(throws: DriveError.exists) { try imported.saveImported(file) }
    var invalid = DriveRun(header: header)
    #expect(throws: DriveError.invalid) {
        try invalid.append(.sample(DriveSample(second: 0, values: [.volts: 13])))
    }
    try invalid.append(.sample(record))
    #expect(throws: DriveError.invalid) { try invalid.append(.sample(record)) }
    try invalid.append(.end)
    #expect(throws: DriveError.invalid) { try invalid.append(.marker(0, "x")) }
}

@Test func graphPreservesShortSpikes() throws {
    var run = DriveRun(header: DriveHeader(simulation: Scenario.road.rawValue))
    for i in 0..<5400 {
        try run.append(.sample(DriveSample(second: i, values: [.rpm: i == 417 ? 4170 : 2100])))
    }
    let stats = try #require(DriveStatistics(run.samples, signal: .rpm))
    #expect(stats.maximum == 4170 && stats.minimum == 2100 && stats.peakAt == 417)
    let reduced = run.envelope(.rpm, pixels: 350)
    #expect(reduced.count <= 720 && reduced.contains { $0.second == 417 })
    #expect(reduced.first?.second == 0 && reduced.last?.second == 5399)
    #expect(DriveStatistics(run.samples, signal: .speed) == nil)
}

@Test func exportTimeFollowsActualSamples() throws {
    let header = DriveHeader(simulation: nil)
    var run = DriveRun(header: header)
    for t in [0, 7] {
        try run.append(.sample(DriveSample(second: t, values: [.rpm: 810])))
    }
    let rows = run.csv.split(separator: "\n")
    #expect(rows.count == 3)
    #expect(rows.last?.contains(header.start.addingTimeInterval(7).ISO8601Format()) == true)
}

@Test func brokenHeadersAreIsolatedAndImportsAreBounded() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let archive = DriveArchive(directory: dir)
    let header = DriveHeader(simulation: Scenario.road.rawValue)
    let out = try archive.begin(header)
    try out.write(contentsOf: DriveArchive.line(.sample(DriveSample(second: 0, values: [.rpm: 780]))))
    try out.close()
    let broken = dir.appending(path: "empty.jsonl")
    try Data().write(to: broken)
    let index = try archive.index()
    #expect(index.headers == [header])
    #expect(index.skipped == 1)
    #expect(try Data(contentsOf: broken).isEmpty)
    var data = try Data(contentsOf: archive.url(header.id))
    data.append(Data(repeating: 123, count: 4100))
    try data.write(to: broken)
    #expect(throws: DriveError.invalid) { _ = try DriveArchive.read(file: broken, checkName: false) }
    try Data(repeating: 10, count: 50000).write(to: broken)
    #expect(throws: (any Error).self) { _ = try DriveArchive.read(file: broken, checkName: false) }
}

@Test func journalPreservesOrderAndStopsOnFailure() async throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let archive = DriveArchive(directory: dir)
    let header = DriveHeader(simulation: nil)
    let journal = DriveJournal(archive: archive, header: header)
    for second in [0, 3, 5, 11, 12, 14] {
        try journal.send(.sample(DriveSample(second: second, values: [.rpm: 810])))
        try journal.send(.marker(second, "Repère \(second)"))
    }
    try journal.send(.end)
    try await journal.close()
    let file = archive.url(header.id)
    let stored = try DriveArchive.read(file: file)
    #expect(stored.samples.count == 6 && stored.marks.count == 6 && stored.complete)
    #expect(throws: DriveError.write) { try journal.send(.end) }
    let collision = DriveJournal(archive: archive, header: header)
    await #expect(throws: (any Error).self) { try await collision.close() }
    #expect(try DriveArchive.read(file: file).samples == stored.samples)
    let another = DriveHeader(simulation: nil)
    let interrupted = DriveJournal(archive: archive, header: another)
    try interrupted.send(.sample(DriveSample(second: 0, values: [.rpm: 950])))
    try interrupted.send(.marker(0, String(repeating: "A", count: 4200)))
    try? interrupted.send(.end)
    await #expect(throws: DriveError.invalid) { try await interrupted.close() }
    let valid = try DriveArchive.read(file: archive.url(another.id))
    #expect(!valid.complete && valid.marks.isEmpty && valid.samples.count == 1)
}
