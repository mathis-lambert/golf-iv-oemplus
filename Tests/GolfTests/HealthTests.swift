import CryptoKit
import Foundation
import GolfCore
import Testing

struct HealthTests {
    private let day = Date(timeIntervalSince1970: 1_780_000_000)
    private var analyses: [Analysis] { Analysis.range(for: UnitLabels.all.first { $0.outputs.isEmpty == false }, diesel: true) }
    private func check(_ volts: Double, rpm: Double?, _ offset: Double = 0) -> (date: Date, report: OBDReport) {
        var report = OBDReport()
        report.voltage = volts
        if let rpm { report.values[.rpm] = rpm }
        return (day.addingTimeInterval(offset), report)
    }

    @Test func batteryAndAlternatorStayApart() {
        let trends = Trend.all(captures: [], analyses: [], checks: [check(12.6, rpm: 0), check(14.1, rpm: 850, 1), check(11.8, rpm: nil, 2)], trips: [])
        #expect(trends.map(\.id) == ["rest", "charge"])
        #expect(trends[0].points.map(\.value) == [12.6])
        #expect(trends[1].fits(14.1) == true && trends[1].fits(13) == false)
    }
    @Test func nothingReadGivesNothing() {
        #expect(Trend.all(captures: [], analyses: analyses, checks: [], trips: []).isEmpty)
    }
    @Test func driftNeedsThreeReadings() {
        func trend(_ values: [Double]) -> Trend {
            Trend("a", "A", "V", source: "", advice: "", points: values.enumerated().map { .init(date: day.addingTimeInterval(Double($0.offset)), value: $0.element) })
        }
        #expect(trend([10, 12]).drift == nil)
        #expect(trend([10, 12, 14, 9]).drift == -3)
        #expect(trend([10]).fits(10) == nil)
    }
    @Test func coolantNeedsAWarmMovingTrip() throws {
        func trip(_ seconds: Range<Int>, speed: Double) throws -> DriveRun {
            var run = DriveRun(header: DriveHeader(simulation: nil, start: day))
            for second in seconds { try run.append(.sample(DriveSample(second: second, values: [.speed: speed, .coolant: second < 600 ? 40 : 88]))) }
            return run
        }
        #expect(Trend.all(captures: [], analyses: [], checks: [], trips: [try trip(0..<500, speed: 60)]).isEmpty)
        #expect(Trend.all(captures: [], analyses: [], checks: [], trips: [try trip(0..<800, speed: 0)]).isEmpty)
        #expect(Trend.all(captures: [], analyses: [], checks: [], trips: [try trip(0..<800, speed: 60)]).first?.points.first?.value == 88)
    }
    @Test func aRepairSitsBetweenItsTwoReadings() {
        let dates = [-3.0, -1, 2, 5].map(day.addingTimeInterval)
        let around = Around(dates, of: day) { $0 }
        #expect(around.before == dates[1] && around.after == dates[2])
        #expect(Around([Date](), of: day) { $0 }.before == nil)
    }
    @Test func capturesOfTheEarlierVersionsStillOpen() throws {
        let capture = Capture(date: day, analysis: "boost", identity: "x", demo: false, units: ["mbar"], points: [.init(id: 0, time: 0, values: [1_000]), .init(id: 1, time: 1, values: [nil])], marks: [1])
        #expect(try JSONDecoder().decode(Capture.self, from: JSONEncoder().encode(capture)) == capture)
        #expect(capture.peak == [1_000] && capture.values(of: 3).isEmpty)
    }

    @Test func aRangeOnlyJudgesItsOwnUnit() throws {
        func field(_ unit: String) throws -> UnitLabels.Field { try JSONDecoder().decode(UnitLabels.Field.self, from: Data("{\"title\":\"a\",\"unit\":\"\(unit)\"}".utf8)) }
        #expect(try field("mg/coup").speaks("mg/cp") && field("°vil").speaks("° avant PMH") && field("brut").speaks("V"))
        #expect(try !field("°").speaks("V") && !field("°vil").speaks("°C"))
    }

    /// An original whose bytes no longer match its name must never pass for the real one.
    @Test func aDamagedOriginalStopsTheBackup() throws {
        let files = FileManager.default, root = files.temporaryDirectory.appending(path: "golf-maps-" + UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let folder = root.appending(path: "GolfIV/cartographie")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let bytes = Data(repeating: 7, count: 4_096), name = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined() + ".bin"
        try bytes.write(to: folder.appending(path: name))
        try Data("{}".utf8).write(to: folder.appending(path: "a.json"))
        let archive = WorkshopArchive(directory: root.appending(path: "GolfIV"), recoveries: root.appending(path: "rescue"))
        let saved = try archive.export(to: root.appending(path: "one"), preferences: Data(), check: { _, _ in })
        #expect(saved.records.keys.contains("cartographie/a.json"))
        try files.removeItem(at: folder.appending(path: name))
        try archive.restore(from: root.appending(path: "one"), approved: saved, localPreferences: Data(), check: { _, _ in })
        #expect(try Data(contentsOf: folder.appending(path: name)) == bytes)
        try Data(repeating: 8, count: 4_096).write(to: folder.appending(path: name))
        #expect(throws: WorkshopArchive.Failure.invalid(name)) { try archive.export(to: root.appending(path: "two"), preferences: Data(), check: { _, _ in }) }
    }
}
