import CoreGraphics
import Foundation
import GolfCore
import Testing

/// All paths point to a unique temporary directory, never Application Support.
struct ServiceFilesTests {
    private let fm = FileManager.default

    private func isolated(_ test: (URL, ServiceFiles) throws -> Void) throws {
        let root = fm.temporaryDirectory.appending(path: "golf-carnet-test-" + UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        try test(root, ServiceFiles(directory: root.appending(path: "local")))
    }

    private func makePDF(at root: URL) throws -> URL {
        let file = root.appending(path: "Facture.pdf")
        var rect = CGRect(x: 0, y: 0, width: 120, height: 200)
        let context = try #require(CGContext(file as CFURL, mediaBox: &rect, nil))
        context.beginPDFPage(nil)
        context.stroke(rect.insetBy(dx: 4, dy: 4))
        context.endPDFPage()
        context.closePDF()
        return file
    }

    private func withReceipt(_ local: ServiceFiles, _ root: URL) throws -> ServiceLog {
        let receipt = try makePDF(at: root)
        var log = ServiceLog()
        log.readings = [MeterReading(km: 125_000)]
        var entry = Intervention(title: "Sonde", operation: .repair, reports: [UUID()])
        entry.odometer = 126_000
        entry.cost = Decimal(1260) / 100
        log.record(entry)
        return try local.save(log, against: ServiceLog(), adding: [receipt], to: entry.id)
    }

    @Test func restoreReplacesJustTheBookAndKeepsLocalRecovery() throws {
        try isolated { root, local in
            let original = try withReceipt(local, root)
            let unrelated = local.directory.appending(path: "garage.json")
            try Data("unchanged".utf8).write(to: unrelated)
            let doc = try #require(original.attachments.first)
            try fm.removeItem(at: root.appending(path: "Facture.pdf"))
            #expect(doc.name == "Facture.pdf")
            #expect(doc.format == .pdf)
            #expect(doc.filename != doc.name)
            _ = try local.verifiedURL(for: doc)

            let snapshot = root.appending(path: "export")
            try local.backup(to: snapshot)
            #expect(!fm.fileExists(atPath: snapshot.appending(path: "garage.json").path))
            #expect(try ServiceFiles(directory: snapshot).validate() == original)
            #expect(throws: (any Error).self) { try local.backup(to: snapshot) }

            var changed = original
            changed.readings.append(MeterReading(km: 131_000))
            changed.entries[0].title = "Correction"
            try local.save(changed, against: original)
            #expect(throws: ServiceError.changed) { try local.save(original, against: original) }
            #expect(throws: ServiceError.changed) { try local.restore(from: snapshot, preview: changed) }
            try local.restore(from: snapshot, preview: original)
            #expect(try local.validate() == original)
            let previous = try #require(
                fm.contentsOfDirectory(at: local.snapshots, includingPropertiesForKeys: nil).first)
            #expect(try ServiceFiles(directory: previous).validate() == changed)
            #expect(try Data(contentsOf: unrelated) == Data("unchanged".utf8))
            let independent = ServiceFiles(directory: root.appending(path: "other"))
            try independent.restore(from: snapshot)
            #expect(try independent.validate() == original)
            #expect(try independent.verifiedURL(for: doc).path != local.verifiedURL(for: doc).path)
        }
    }

    @Test func corruptionMissingFileAndStaleSnapshotsAreRejectedBeforeMutation() throws {
        try isolated { root, local in
            let original = try withReceipt(local, root)
            let snapshot = ServiceFiles(directory: root.appending(path: "export"))
            try local.backup(to: snapshot.directory)
            let url = try snapshot.verifiedURL(for: #require(original.attachments.first))
            var bytes = try Data(contentsOf: url)
            bytes[bytes.count / 2] ^= 0x4
            try bytes.write(to: url)
            #expect(throws: (any Error).self) { try local.restore(from: snapshot.directory) }
            try fm.removeItem(at: url)
            #expect(throws: (any Error).self) { try local.restore(from: snapshot.directory) }
            #expect(throws: (any Error).self) { try local.restore(from: root) }
            #expect(!fm.fileExists(atPath: local.snapshots.path))
            #expect(try local.validate() == original)
        }
    }

    @Test func attachmentLinksAndInvalidImportsLeaveNoPartialEntry() throws {
        try isolated { root, local in
            let pdf = try makePDF(at: root)
            let invalid = root.appending(path: "fake.jpg")
            try Data("Not a photo".utf8).write(to: invalid)
            var book = ServiceLog()
            let entry = Intervention(title: "Révision")
            book.record(entry)
            for files in [[pdf, invalid], [pdf, pdf]] {
                #expect(throws: (any Error).self) {
                    try local.save(book, against: ServiceLog(), adding: files, to: entry.id)
                }
                #expect(try local.load() == ServiceLog())
                #expect(
                    try fm.contentsOfDirectory(
                        atPath: local.directory.appending(path: "justificatifs").path
                    ).isEmpty)
                #expect(fm.fileExists(atPath: pdf.path))
            }
            let copy = try local.save(book, against: ServiceLog(), adding: [pdf], to: entry.id)
            let path = try local.verifiedURL(for: #require(copy.attachments.first))
            try fm.removeItem(at: path)
            try fm.createSymbolicLink(at: path, withDestinationURL: pdf)
            #expect(throws: (any Error).self) { try local.validate() }
            let destination = root.appending(path: "export")
            #expect(throws: (any Error).self) { try local.backup(to: destination) }
            #expect(!fm.fileExists(atPath: destination.path))
        }
    }
    @Test func unreadableLocalFileSurvivesRecovery() throws {
        try isolated { root, local in
            let original = try withReceipt(local, root)
            let snapshot = root.appending(path: "export")
            try local.backup(to: snapshot)
            let corrupted = Data("corrupt".utf8)
            try corrupted.write(to: local.directory.appending(path: "entretien.json"))
            #expect(throws: (any Error).self) { try local.save(ServiceLog(), against: ServiceLog()) }
            try local.restore(from: snapshot)
            #expect(try local.validate() == original)
            let before = try #require(
                fm.contentsOfDirectory(at: local.snapshots, includingPropertiesForKeys: nil).first)
            #expect(try Data(contentsOf: before.appending(path: "entretien.json")) == corrupted)
        }
    }

    @Test func unreadableImageHeadersCannotStandInForRealReceipts() throws {
        try isolated { root, local in
            let png = try #require(
                Data(
                    base64Encoded:
                        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
                ))
            let file = root.appending(path: "Sonde.png")
            let repair = Intervention(title: "Sonde", operation: .repair)
            var log = ServiceLog()
            log.record(repair)
            try png.prefix(40).write(to: file)
            #expect(throws: (any Error).self) {
                try local.save(log, against: ServiceLog(), adding: [file], to: repair.id)
            }
            #expect(try local.load() == ServiceLog())
            try png.write(to: file)
            let saved = try local.save(log, against: ServiceLog(), adding: [file], to: repair.id)
            #expect(saved.attachments.first?.format == .png)
            #expect(try local.validate() == saved)
        }
    }

    @Test func missingBookDoesNotDiscardUnindexedReceiptsDuringRestore() throws {
        try isolated { root, local in
            let saved = try withReceipt(local, root)
            let copy = root.appending(path: "copy")
            try local.backup(to: copy)
            let receipt = try #require(saved.attachments.first)
            let pdf = try local.verifiedURL(for: receipt)
            let damaged = Data("damaged receipt".utf8)
            try damaged.write(to: pdf)
            try fm.removeItem(at: local.directory.appending(path: "entretien.json"))
            try local.restore(from: copy, preview: saved)
            #expect(try local.validate() == saved)
            let previous = try #require(
                fm.contentsOfDirectory(at: local.snapshots, includingPropertiesForKeys: nil).first)
            let kept = previous.appending(path: "justificatifs/" + receipt.filename)
            #expect(try Data(contentsOf: kept) == damaged)
        }
    }

    @Test func workshopRetainsInvoicesInTrashAndRejectsDirectoryAliases() throws {
        try isolated { root, local in
            let saved = try withReceipt(local, root)
            var trash = saved
            trash.entries[0].removedAt = .now
            try local.save(trash, against: saved)
            let archive = WorkshopArchive(directory: local.directory)
            let copy = root.appending(path: "workshop")
            let check: WorkshopArchive.Check = { _, _ in }
            let preview = try archive.export(to: copy, preferences: Data(), check: check)
            #expect(preview.service.history.isEmpty)
            #expect(preview.service.attachments == saved.attachments)
            let original = try #require(saved.attachments.first)
            let imported = ServiceFiles(directory: copy.appending(path: "donnees"))
            #expect(
                try Data(contentsOf: imported.verifiedURL(for: original))
                    == Data(contentsOf: local.verifiedURL(for: original)))
            let docs = imported.directory.appending(path: "justificatifs")
            try fm.removeItem(at: docs)
            try fm.createSymbolicLink(
                at: docs, withDestinationURL: local.directory.appending(path: "justificatifs"))
            #expect(throws: (any Error).self) { try archive.inspect(copy, check: check) }
            #expect(throws: (any Error).self) { try imported.validate() }
            #expect(try local.validate() == trash)
        }
    }

    @Test func conflictingReceiptIDsLeaveTheExistingInvoiceIntact() throws {
        try isolated { root, local in
            let current = try withReceipt(local, root)
            let receipt = try #require(current.attachments.first)
            let other = ServiceFiles(directory: root.appending(path: "other"))
            let pdf = try makePDF(at: root)
            let replacement = try FileHandle(forWritingTo: pdf)
            try replacement.seekToEnd()
            try replacement.write(contentsOf: Data("\n% Another invoice\n".utf8))
            try replacement.close()
            var log = ServiceLog()
            let entry = Intervention(title: "Intervention")
            log.record(entry)
            let saved = try other.save(log, against: ServiceLog(), adding: [pdf], to: entry.id)
            let alternate = try #require(saved.attachments.first)
            #expect(alternate.sha256 != receipt.sha256)
            let path = try other.verifiedURL(for: alternate)
            try fm.moveItem(at: path, to: path.deletingLastPathComponent().appending(path: receipt.filename))
            let json = String(decoding: try JSONEncoder().encode(saved), as: UTF8.self)
                .replacingOccurrences(of: alternate.id.uuidString, with: receipt.id.uuidString)
            try Data(json.utf8).write(to: other.directory.appending(path: "entretien.json"))
            _ = try other.validate()
            #expect(throws: (any Error).self) { try local.restore(from: other.directory) }
            #expect(try local.validate() == current)
        }
    }

    @Test func localBookCannotBeItsOwnExportOrImport() throws {
        try isolated { _, local in
            var book = ServiceLog()
            book.record(Intervention(title: "Filtre"))
            try local.save(book, against: ServiceLog())
            #expect(throws: (any Error).self) {
                try local.backup(to: local.directory.appending(path: "nested"))
            }
            #expect(throws: (any Error).self) { try local.restore(from: local.directory) }
            #expect(!fm.fileExists(atPath: local.snapshots.path))
            #expect(try local.validate() == book)
        }
    }

    @Test func selfReferencesDuplicatesAndInvalidRangesReject() throws {
        try isolated { (_, local) throws in
            var book = ServiceLog()
            var a = Intervention(title: "Vidange")
            let b = a.completion()
            a.renews = b.id
            book.entries = [a, b]
            #expect(throws: (any Error).self) { try local.save(book, against: ServiceLog()) }
            a.renews = nil
            book.entries = [a, a]
            #expect(throws: (any Error).self) { try local.save(book, against: ServiceLog()) }
            book.entries = [a, b, a.completion()]
            #expect(throws: (any Error).self) { try local.save(book, against: ServiceLog()) }
            book.entries = [Intervention(title: "Rappel", operation: .reminder)]
            #expect(throws: (any Error).self) { try local.save(book, against: ServiceLog()) }
            book.entries = []
            book.readings = [MeterReading(km: Int.max)]
            #expect(throws: (any Error).self) { try local.save(book, against: ServiceLog()) }
            book.readings.removeAll()
            book.warningKm = 0
            #expect(throws: (any Error).self) { try local.save(book, against: ServiceLog()) }
            #expect(try local.load() == ServiceLog())
        }
    }
}
