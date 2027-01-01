import Foundation
import GolfCore
import Testing

struct WorkshopArchiveTests {
    private var preferences: Data { Data("known".utf8) }
    private var check: WorkshopArchive.Check {
        { records, raw in
            guard raw == Data("known".utf8) else { throw WorkshopArchive.Failure.invalid("settings") }
            if let data = records["garage.json"] {
                let config = try JSONDecoder().decode(Configuration.self, from: data)
                if !config.isValid { throw WorkshopArchive.Failure.invalid("garage") }
            }
        }
    }

    private func isolated(_ test: (URL, WorkshopArchive) throws -> Void) throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: "golf-backup-tests-" + UUID().uuidString)
        let current = root.appending(path: "GolfIV")
        try fm.createDirectory(at: current, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try test(root, WorkshopArchive(directory: current))
    }

    private func seed(_ folder: URL) throws -> (URL, ServiceLog) {
        try JSONEncoder().encode(Configuration()).write(to: folder.appending(path: "garage.json"))
        var book = ServiceLog()
        book.readings = [MeterReading(km: 189_444)]
        try ServiceFiles(directory: folder).save(book, against: ServiceLog())
        let trips = DriveArchive(directory: folder.appending(path: "roulages"))
        let trip = DriveHeader(simulation: Scenario.road.rawValue)
        let handle = try trips.begin(trip)
        defer { try? handle.close() }
        try handle.write(
            contentsOf: DriveArchive.line(.sample(DriveSample(second: 0, values: [.speed: 33]))))
        try handle.write(contentsOf: DriveArchive.line(.end))
        return (trips.url(trip.id), book)
    }

    @Test func exportRecoveryAndUndoPreserveUnrelatedLocalFiles() throws {
        try isolated { root, archive in
            let fm = FileManager.default
            let (trip, book) = try seed(archive.directory)
            let localOnly = archive.directory.appending(path: "personnel.txt")
            try Data("local".utf8).write(to: localOnly)
            let destination = root.appending(path: "copy")
            let preview = try archive.export(to: destination, preferences: preferences, check: check)
            #expect(preview.drives == 1)
            #expect(preview.service == book)
            #expect(preview.records.count == 2)
            #expect(try archive.inspect(destination, check: check).id == preview.id)
            #expect(!fm.fileExists(atPath: destination.appending(path: "donnees/personnel.txt").path))
            try Data("only in copy".utf8).write(to: destination.appending(path: "donnees/unexpected.txt"))
            try fm.removeItem(at: trip)
            var changed = book
            changed.readings.append(MeterReading(km: 196_351))
            try ServiceFiles(directory: archive.directory).save(changed, against: book)
            let previous = try archive.restore(
                from: destination, approved: preview, localPreferences: preferences, check: check)
            #expect(try ServiceFiles(directory: archive.directory).validate() == book)
            #expect(try DriveArchive.read(file: trip).samples.count == 1)
            let index = try DriveArchive(directory: trip.deletingLastPathComponent()).index()
            #expect(index.skipped == 0)
            #expect(index.headers.count == preview.drives)
            #expect(try Data(contentsOf: localOnly) == Data("local".utf8))
            #expect(!fm.fileExists(atPath: archive.directory.appending(path: "unexpected.txt").path))
            let before = try archive.inspect(previous, check: check)
            #expect(before.service == changed)
            #expect(before.drives == 0)
            try archive.restore(
                from: previous, approved: before, localPreferences: preferences, check: check)
            #expect(try ServiceFiles(directory: archive.directory).validate() == changed)
            #expect(!fm.fileExists(atPath: trip.path))
        }
    }

    @Test func previewIsPinnedAndInvalidTripLeavesCurrentDataIntact() throws {
        try isolated { root, archive in
            let (trip, book) = try seed(archive.directory)
            let a = root.appending(path: "a")
            let b = root.appending(path: "b")
            let first = try archive.export(to: a, preferences: preferences, check: check)
            let second = try archive.export(to: b, preferences: preferences, check: check)
            #expect(throws: WorkshopArchive.Failure.modified) {
                try archive.restore(from: a, approved: second, localPreferences: preferences, check: check)
            }
            let copy = a.appending(path: "donnees/roulages/" + trip.lastPathComponent)
            try Data("invalid".utf8).write(to: copy)
            #expect(throws: (any Error).self) {
                try archive.restore(from: a, approved: first, localPreferences: preferences, check: check)
            }
            #expect(try ServiceFiles(directory: archive.directory).validate() == book)
            #expect(try DriveArchive.read(file: trip).complete)
        }
    }

    @Test func tamperingValidJSONAndDroppedRecordsAreDetected() throws {
        try isolated { root, archive in
            _ = try seed(archive.directory)
            let file = root.appending(path: "backup")
            let original = try archive.export(to: file, preferences: preferences, check: check)
            let garage = file.appending(path: "donnees/garage.json")
            var config = Configuration()
            config.five = false
            try JSONEncoder().encode(config).write(to: garage)
            #expect(throws: WorkshopArchive.Failure.modified) { try archive.inspect(file, check: check) }
            try FileManager.default.removeItem(at: garage)
            #expect(throws: WorkshopArchive.Failure.modified) {
                try archive.restore(
                    from: file, approved: original, localPreferences: preferences, check: check)
            }
            #expect(throws: WorkshopArchive.Failure.destination) {
                try archive.export(to: file, preferences: preferences, check: check)
            }
            #expect(throws: WorkshopArchive.Failure.destination) {
                try archive.export(
                    to: archive.directory.appending(path: "nested"), preferences: preferences, check: check)
            }
        }
    }

    @Test func badPreferencesAndSymlinksAbortBeforePublishing() throws {
        try isolated { root, archive in
            _ = try seed(archive.directory)
            let destination = root.appending(path: "copy")
            #expect(throws: (any Error).self) {
                try archive.export(to: destination, preferences: Data("bad".utf8), check: check)
            }
            let file = archive.directory.appending(path: "banc.json")
            try FileManager.default.createSymbolicLink(
                at: file, withDestinationURL: archive.directory.appending(path: "garage.json"))
            #expect(throws: (any Error).self) {
                try archive.export(to: destination, preferences: preferences, check: check)
            }
            #expect(!FileManager.default.fileExists(atPath: destination.path))
        }
    }

    @Test func indexCanSkipBadRecordingsButBackupMustWarn() throws {
        try isolated { root, archive in
            let (trip, _) = try seed(archive.directory)
            let folder = trip.deletingLastPathComponent()
            let bad = folder.appending(path: "broken.jsonl")
            try Data("bad".utf8).write(to: bad)
            let index = try DriveArchive(directory: folder).index()
            #expect(index.skipped == 1)
            #expect(index.headers.count == 1)
            let output = root.appending(path: "copy")
            #expect(throws: (any Error).self) {
                try archive.export(to: output, preferences: preferences, check: check)
            }
            #expect(!FileManager.default.fileExists(atPath: output.path))
            #expect(FileManager.default.fileExists(atPath: bad.path))
        }
    }

    @Test func damagedLocalDataRequiresSeparateConsentAndSurvivesAsRawBytes() throws {
        try isolated { root, archive in
            let (trip, book) = try seed(archive.directory)
            let copy = root.appending(path: "copy")
            let approved = try archive.export(to: copy, preferences: preferences, check: check)
            let json = archive.directory.appending(path: "garage.json")
            let unreadable = Data("truncated".utf8)
            try unreadable.write(to: json)
            try unreadable.write(to: trip)
            do {
                try archive.restore(from: copy, approved: approved, localPreferences: preferences, check: check)
                Issue.record("Expected explicit opt-in before retaining an unreadable snapshot")
            } catch WorkshopArchive.Failure.localDamage {}
            #expect(try Data(contentsOf: json) == unreadable)
            #expect(!FileManager.default.fileExists(atPath: archive.recoveries.path))

            let previous = try archive.restore(
                from: copy, approved: approved, localPreferences: preferences, check: check,
                allowRawRecovery: true)
            #expect(try Data(contentsOf: previous.appending(path: "preferences.json")) == preferences)
            #expect(try Data(contentsOf: previous.appending(path: "donnees/garage.json")) == unreadable)
            let raw = previous.appending(path: "donnees/roulages/" + trip.lastPathComponent)
            #expect(try Data(contentsOf: raw) == unreadable)
            #expect(throws: (any Error).self) { try archive.inspect(previous, check: check) }
            #expect(try Data(contentsOf: json) == approved.records["garage.json"])
            #expect(try DriveArchive.read(file: trip).complete)
            #expect(try ServiceFiles(directory: archive.directory).validate() == book)
        }
    }

    @Test func explicitRecoveryCannotBypassDamagedSourceOrCopyNestedLinks() throws {
        try isolated { root, archive in
            let fm = FileManager.default
            _ = try seed(archive.directory)
            let copy = root.appending(path: "copy")
            let approved = try archive.export(to: copy, preferences: preferences, check: check)
            let local = archive.directory.appending(path: "garage.json")
            let old = Data("unreadable".utf8)
            try old.write(to: local)
            let folder = archive.directory.appending(path: "sauvegardes-entretien/previous")
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let link = folder.appending(path: "alias")
            try fm.createSymbolicLink(at: link, withDestinationURL: copy)
            #expect(throws: WorkshopArchive.Failure.invalid("alias")) {
                try archive.restore(
                    from: copy, approved: approved, localPreferences: preferences, check: check,
                    allowRawRecovery: true)
            }
            #expect(try Data(contentsOf: local) == old)
            try fm.removeItem(at: link)
            try old.write(to: copy.appending(path: "donnees/garage.json"))
            #expect(throws: (any Error).self) {
                try archive.restore(
                    from: copy, approved: approved, localPreferences: preferences, check: check,
                    allowRawRecovery: true)
            }
            #expect(try Data(contentsOf: local) == old)
            #expect(!fm.fileExists(atPath: archive.recoveries.path))
        }
    }

    @Test func failedStageNeverCommitsOrPublishesPartialRecovery() throws {
        try isolated { root, archive in
            let fm = FileManager.default
            let (trip, book) = try seed(archive.directory)
            let copy = root.appending(path: "copy")
            let approved = try archive.export(to: copy, preferences: preferences, check: check)
            let trips = try Data(contentsOf: trip)
            let refuseStage: WorkshopArchive.Check = { _, _ in
                // Only fail once the staging directory and recovery manifest exist.
                if FileManager.default.fileExists(atPath: archive.recoveries.path) {
                    throw WorkshopArchive.Failure.invalid("staged")
                }
            }
            #expect(throws: WorkshopArchive.Failure.invalid("staged")) {
                try archive.restore(
                    from: copy, approved: approved, localPreferences: preferences, check: refuseStage)
            }
            #expect(try fm.contentsOfDirectory(atPath: archive.recoveries.path).isEmpty)
            #expect(try Data(contentsOf: trip) == trips)
            #expect(try ServiceFiles(directory: archive.directory).validate() == book)
        }
    }
}
