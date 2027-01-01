import Foundation
import Testing

@testable import Tuning

@Suite struct ExportTests {
    let original = Samples.ajm

    private func modest(_ original: Calibration) throws -> Draft {
        var draft = Draft(original)
        for kind in [MapKind.driverWish, .torqueLimiter] {
            let map = original.the(kind)
            try draft.apply(.percent(3), to: map, .init(all: map), allBlocks: true)
        }
        return draft
    }
    private func export(_ draft: Draft) throws -> Export {
        try Export(draft.revision(name: "Souple", note: "Trois pour cent"), of: Samples.project(draft.original), on: draft.original, acceptWarnings: true)
    }

    @Test func onlyExpectedBytesChange() throws {
        for sample in [Samples.ajm, Samples.asz, Samples.first] {
            let draft = try modest(sample)
            let export = try export(draft)
            let variant = try #require(sample.checksum.variant)
            let slots = variant.regions.flatMap { Array($0.upperBound - 4..<$0.upperBound) }
            let cells = draft.changes.flatMap { [$0.address, $0.address + 1] }
            let changed = Set(sample.firmware.differences(with: export.firmware).joined())
            #expect(changed.isSubset(of: Set(cells + slots)))
            #expect(export.firmware.bytes[0..<0x4C000] == sample.firmware.bytes[0..<0x4C000])
            #expect(export.firmware.bytes[0x7C000...] == sample.firmware.bytes[0x7C000...])
            let result = Calibration(export.firmware)
            #expect(result.isEditable && result.checksum.variant == variant)
            #expect(result.maps == sample.maps)
            #expect(export.repaired.count == 3)
        }
    }

    @Test func oneReadingIsNotEnough() throws {
        let real = Samples.altered { file in
            for position in file.positions(of: "DEMO906019AJ") { file.replace(Array("038906019AJ ".utf8), at: position) }
        }
        #expect(real.isEditable && !real.identity.isDemo)
        let first = Date(timeIntervalSince1970: 1_000)
        var project = Project(name: "Vraie", original: real, source: first)
        let revision = try modest(real).revision(name: "Un")
        #expect(throws: ExportError.singleReading) { try Export(revision, of: project, on: real, acceptWarnings: true) }
        var damaged = real.firmware.data
        damaged[0x200] ^= 1
        #expect(throws: ProjectError.readingsDiffer) { try project.confirm(damaged, written: .now) }
        #expect(throws: ProjectError.sameFile) { try project.confirm(real.firmware.data, written: first) }
        try project.confirm(real.firmware.data, written: .now)
        project = try Project(encoded: project.encoded())
        let export = try Export(revision, of: project, on: real, acceptWarnings: true)
        project.ship(export, version: "Un")
        #expect(project.shipment(of: export.firmware.data)?.version == "Un" && project.shipment(of: damaged) == nil)
    }

    @Test func untouchedRegionsKeepTheirChecksum() throws {
        var draft = Draft(original)
        try draft.apply(.add(0.5), to: original.the(.torqueLimiter, 2), .at(2, 7))
        let export = try export(draft)
        #expect(export.repaired == [0x64000..<0x70000])
        for region in ChecksumVariant.rev2.regions where region.lowerBound != 0x64000 {
            #expect(export.firmware.bytes[region] == original.firmware.bytes[region])
        }
    }

    /// Random edits: either refused, or proven clean.
    @Test func randomProjectsNeverLeak() throws {
        var random = SplitMix(state: 2_024)
        let maps = original.maps.filter { $0.lock == nil }
        var exported = 0
        for _ in 0..<14 {
            var draft = Draft(original)
            for _ in 0..<3 {
                let map = maps[Int(random.next() % UInt64(maps.count))]
                let cell = MapCell(row: Int(random.next() % UInt64(map.rowCount)), column: Int(random.next() % UInt64(map.columnCount)))
                let shift = Double(Int(random.next() % 40) - 20) / 10
                try? draft.apply(.percent(shift), to: map, .init(cell), allBlocks: random.next() % 2 == 0)
            }
            guard draft.hasChanges, let export = try? export(draft) else { continue }
            exported += 1
            let comparison = Comparison(original, Calibration(export.firmware))
            #expect(comparison.unexplained.isEmpty && comparison.program.isEmpty)
            #expect(comparison.maps.reduce(0) { $0 + $1.cells.count } == draft.changes.count)
        }
        #expect(exported > 0)
    }

    @Test func proofCatchesAStrayByte() throws {
        let draft = try modest(original)
        let export = try export(draft)
        func prove(_ firmware: Firmware) throws {
            try Export.prove(firmware, original, draft.changes, export.repaired, .rev2)
        }
        try prove(export.firmware)
        // Checksums made right again, so that only the byte comparison can object.
        for address in [0x20000, 0x58800, 0x63000, 0x7F000, 0x100] {
            var firmware = export.firmware
            firmware.replace([firmware.bytes[address] ^ 0x10], at: address)
            SyntheticImage.seal(&firmware, .rev2)
            #expect(throws: ExportError.self) { try prove(firmware) }
        }
        var broken = export.firmware
        broken.replace([broken.bytes[0x63FFC] ^ 1], at: 0x63FFC)
        #expect(throws: ExportError.self) { try prove(broken) }
    }

    @Test func nothingToExportAndReadOnly() {
        #expect(throws: ExportError.nothingToExport) {
            try Export(Draft(original).revision(name: "Vide"), of: Samples.project(), on: original)
        }
        #expect(throws: ExportError.self) {
            try Export(Revision(name: "", changes: []), of: Samples.project(Samples.y2002), on: Samples.y2002)
        }
        #expect(throws: ExportError.project(.wrongOriginal)) {
            try Export(try modest(original).revision(name: ""), of: Samples.project(Samples.asz), on: original)
        }
    }

    @Test func summaryTellsEverything() throws {
        let export = try export(try modest(original))
        for text in [original.sha256, export.sha256, "DEMO906019AJ", "1037DEMO01", "Souple", "Trois pour cent", "DÉMONSTRATION", "Limiteur de couple", "→"] {
            #expect(export.summary.contains(text), "\(text)")
        }
    }

    @Test func writesAndProtectsTheOriginal() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let export = try export(try modest(original))
        let source = folder.appending(path: "origine.bin")
        try original.firmware.data.write(to: source)
        #expect(throws: ExportError.wouldReplaceOriginal) { try export.write(to: source) }
        #expect(try Data(contentsOf: source) == original.firmware.data)
        let target = folder.appending(path: "souple.bin")
        try export.write(to: target)
        #expect(export.verify(readBack: try Data(contentsOf: target)) == .identical)
        #expect(throws: ExportError.self) { try export.write(to: folder.appending(path: "absent/souple.bin")) }
    }

    @Test func readBackVerdicts() throws {
        let export = try export(try modest(original))
        var random = SplitMix(state: 8)
        #expect(export.verify(readBack: export.firmware.data).isSafe)
        #expect(export.verify(readBack: original.firmware.data) == .original)
        for _ in 0..<5 {
            var data = export.firmware.data
            let address = Int(random.next() % UInt64(Firmware.size))
            data[address] ^= 1 << UInt8(random.next() % 8)
            #expect(export.verify(readBack: data) == .different(bytes: 1, ranges: [address..<address + 1]))
        }
        #expect(export.verify(readBack: Data(export.firmware.data.prefix(0x7FFFE))) == .unreadable(.wrongSize(0x7FFFE)))
        #expect(export.verify(readBack: Data(repeating: 0xFF, count: Firmware.size)) == .unreadable(.blank))
        #expect(verify(readBack: original.firmware.data, against: export.firmware).isSafe == false)
    }

    @Test func comparison() throws {
        #expect(Comparison(original, original).isIdentical)
        var draft = Draft(original)
        try draft.apply(.add(1), to: original.the(.torqueLimiter), .at(2, 7))
        let small = Comparison(draft)
        #expect(small.maps.count == 1)
        let gap = try #require(small.maps[0].largest?.gap)
        #expect(abs(gap - 1) < 0.001)
        let foreign = Samples.altered { firmware in
            firmware.write(1, at: 0x20000)
            firmware.write(1, at: 0x58800)
            firmware.write(3_000, at: original.the(.boostCutoff).address)
        }
        let comparison = Comparison(original, foreign)
        #expect(Comparison.count(comparison.program) == 2)
        #expect(Comparison.count(comparison.unexplained) == 2)
        #expect(comparison.maps.map(\.map.kind) == [.boostCutoff])
        #expect(comparison.warnings.count >= 2)
        #expect(!Comparison(original, Samples.asz).sameIdentity)
        #expect(!Comparison(original, Samples.first).sameStructure)
    }
}
