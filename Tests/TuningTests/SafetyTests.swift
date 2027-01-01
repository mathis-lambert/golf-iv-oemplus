import Foundation
import Testing

@testable import Tuning

@Suite struct SafetyTests {
    let original = Samples.ajm

    /// A draft that must break one rule.
    private func draft(breaking rule: SafetyFinding.Rule) throws -> Draft {
        var draft = Draft(original)
        func all(_ kind: MapKind, _ operation: CellOperation, _ range: CellRange? = nil, index: Int = 0) throws {
            let map = original.the(kind, index: index)
            try draft.apply(operation, to: map, range ?? .init(all: map), allBlocks: true)
        }
        switch rule {
        case .smoke: try all(.smokeLimiter, .percent(12))
        case .torque:
            try all(.driverWish, .percent(20))
            try all(.torqueLimiter, .percent(20))
        case .boost: try all(.boostTarget, .set(2_300), .at(6, 9))
        case .cutoff: try all(.boostTarget, .set(2_360), .at(6, 9))
        case .duration: try all(.injectionDuration, .percent(3), .at(12, 14), index: 5)
        case .injectionEnd: try all(.injectionStart, .add(-1.9), index: 9)
        case .injectionStart: try all(.injectionStart, .add(2.5), .at(6, 6))
        case .duty: try all(.boostDuty, .add(-21), .at(3, 1))
        case .slope: try all(.torqueLimiter, .set(0), .at(2, 9))
        case .demand: try all(.driverWish, .add(6), .init(rows: 6...9, columns: 7...7))
        case .injectorRange:
            try all(.driverWish, .set(63), .init(rows: 5...9, columns: 7...7))
            try all(.torqueLimiter, .set(63), .init(rows: 0...2, columns: 6...12))
        case .divergence: try draft.apply(.add(0.5), to: original.the(.torqueLimiter), .at(2, 8))
        case .pedal: try all(.driverWish, .set(20), .init(rows: 0...9, columns: 0...0))
        case .overspeed: try all(.torqueLimiter, .set(20), .init(rows: 0...2, columns: 19...19))
        case .altitude:
            let map = original.the(.torqueLimiter)
            for column in 4...14 { try all(.torqueLimiter, .set(map.values(in: original.firmware)[2][column]), .init(rows: 0...1, columns: column...column)) }
        case .durationShape: for index in 0..<6 { try all(.injectionDuration, .set(4), .init(rows: 0...1, columns: 0...14), index: index) }
        case .turboShape: try all(.boostLimit, .set(2_150), .init(rows: 0...9, columns: 0...9))
        case .integrity, .recognition, .plausible, .unverifiable: Issue.record("Règle testée à part")
        }
        return draft
    }

    @Test func untouchedFileIsClean() {
        for sample in [Samples.ajm, Samples.asz, Samples.first] {
            #expect(Safety.check(Draft(sample)).findings.isEmpty)
        }
    }

    @Test(arguments: [
        SafetyFinding.Rule.smoke, .torque, .boost, .cutoff, .duration, .injectionEnd, .injectionStart, .duty, .slope, .demand, .injectorRange,
        .pedal, .overspeed, .altitude, .durationShape, .turboShape,
    ]) func eachRuleBlocksTheExport(_ rule: SafetyFinding.Rule) throws {
        let draft = try draft(breaking: rule)
        let report = Safety.check(draft)
        #expect(report.has(rule, .block))
        for finding in report.findings {
            #expect(!finding.message.isEmpty && !finding.mapTitle.isEmpty)
            if finding.rule == rule { #expect(finding.cell != nil && finding.value != nil && finding.limit != nil) }
        }
        #expect(Set(report.findings.map(\.id)).count == report.findings.count)
        do {
            _ = try Export(draft.revision(name: "Trop"), of: Samples.project(), on: original, acceptWarnings: true)
            Issue.record("L’export aurait dû être refusé")
        } catch let ExportError.blocked(findings) {
            #expect(findings.contains { $0.rule == rule })
        }
    }

    /// Ordinary work stays possible: a little more torque and boost everywhere, original shape kept.
    @Test func reasonableStageOnePasses() throws {
        var draft = Draft(original)
        for kind in [MapKind.driverWish, .torqueLimiter] { try draft.apply(.percent(5), to: original.the(kind), .init(all: original.the(kind)), allBlocks: true) }
        try draft.apply(.add(40), to: original.the(.boostTarget), .init(rows: 3...12, columns: 5...9), allBlocks: true)
        try draft.apply(.add(40), to: original.the(.boostLimit), .init(rows: 6...9, columns: 0...9), allBlocks: true)
        let report = Safety.check(draft)
        #expect(report.blocks.isEmpty, "\(report.blocks.map(\.message))")
    }

    @Test func recirculationNeverPassesForTheTurbo() {
        let swapped = Samples.altered { file in
            for block in 1...3 {
                let air = original.the(.recirculation, block), duty = original.the(.boostDuty, block)
                file.write(Int16(bitPattern: 0xE9B2), at: air.columns!.address)
                file.write(100, at: air.rows!.address + 4)
                file.write(0, at: duty.rows!.address + 4)
            }
        }
        #expect(swapped.map(at: original.the(.recirculation).address)?.lock != nil)
    }

    @Test func cautiousChangeNeedsAcknowledgement() throws {
        let draft = try draft(breaking: .divergence)
        let report = Safety.check(draft)
        #expect(report.allowsExport && report.has(.divergence, .warning))
        #expect(throws: ExportError.self) { try Export(draft.revision(name: "Un"), of: Samples.project(), on: original) }
        _ = try Export(draft.revision(name: "Un"), of: Samples.project(), on: original, acceptWarnings: true)
    }

    @Test func foreignBytesAreSeen() {
        var firmware = original.firmware
        firmware.write(1, at: 0x20000)
        #expect(Safety.check(firmware, against: original).has(.integrity, .block))
        firmware = original.firmware
        firmware.write(3_000, at: original.the(.boostCutoff).address)
        #expect(Safety.check(firmware, against: original).has(.integrity, .block))
        firmware = original.firmware
        firmware.write(900, at: original.the(.driverWish).rows!.address + 8)
        #expect(Safety.check(firmware, against: original).has(.integrity, .block))
        firmware = original.firmware
        firmware.write(-5, at: original.the(.driverWish).address)
        #expect(Safety.check(firmware, against: original).has(.plausible, .block))
    }

    @Test func missingReferenceMapsBlock() throws {
        let blind = Samples.altered { firmware in
            for block in 1...3 { firmware.write(0, at: original.the(.boostCutoff, block).address) }
        }
        #expect(blind.map(.boostCutoff, in: 1) == nil)
        #expect(blind.isEditable)
        var draft = Draft(blind)
        try draft.apply(.add(10), to: blind.the(.boostTarget), .at(6, 6), allBlocks: true)
        #expect(Safety.check(draft).has(.unverifiable, .block))
    }

    @Test func advanceWarnsFromOneDegree() throws {
        for (shift, warning, block) in [(0.9, false, false), (1.0, true, false), (-1.0, true, false), (2.0, true, false), (2.1, false, true)] {
            var draft = Draft(original)
            try draft.apply(.add(shift), to: original.the(.injectionStart, index: 4), .at(5, 5), allBlocks: true)
            let report = Safety.check(draft)
            #expect(report.has(.injectionStart, .warning) == warning, "\(shift)")
            #expect(report.has(.injectionStart, .block) == block, "\(shift)")
        }
    }

    @Test func turboChangesTheCeiling() throws {
        #expect(Turbocharger.unknown.ceiling(original: 2_110) == 2_210)
        #expect(Turbocharger.unknown.ceiling(original: 2_500) == 2_350)
        #expect(Turbocharger.vnt15.ceiling(original: 2_200) == 2_250)
        #expect(Turbocharger.gt1749vb.ceiling(original: 2_110) == 2_650)
        var draft = Draft(original)
        try draft.apply(.set(2_260), to: original.the(.boostTarget), .at(6, 9), allBlocks: true)
        #expect(Safety.check(draft).has(.boost, .block))
        #expect(!Safety.check(draft, turbo: .gt1749vb).has(.boost, .block))
        // A bigger turbo never lifts the cutoff.
        try draft.apply(.set(2_400), to: original.the(.boostTarget), .at(6, 9), allBlocks: true)
        #expect(Safety.check(draft, turbo: .gt1749vb).has(.cutoff, .block))
    }

    /// Longer durations add fuel without changing any displayed quantity.
    @Test func hiddenFuelIsCounted() throws {
        var draft = Draft(original)
        for index in 0..<6 {
            try draft.apply(
                .percent(20), to: original.the(.injectionDuration, index: index), .init(rows: 8...11, columns: 4...8), allBlocks: true)
        }
        let report = Safety.check(draft)
        #expect(report.has(.torque, .block))
        #expect(report.has(.smoke, .block))
    }

    @Test func loweringIsAlwaysAllowed() throws {
        var draft = Draft(original)
        for kind in [MapKind.torqueLimiter, .smokeLimiter] {
            let map = original.the(kind)
            try draft.apply(.percent(-3), to: map, .init(all: map), allBlocks: true)
        }
        #expect(Safety.check(draft).allowsExport)
    }

    @Test func estimate() throws {
        let stock = try #require(PowerEstimate(original, block: 1))
        let torque = try #require(stock.peakTorque)
        let power = try #require(stock.peakPower)
        #expect(abs(torque.torque - 285) < 2)
        #expect((105...125).contains(power.power))
        var draft = Draft(original)
        for kind in [MapKind.driverWish, .torqueLimiter] {
            let map = original.the(kind)
            try draft.apply(.percent(4), to: map, .init(all: map), allBlocks: true)
        }
        let more = try #require(PowerEstimate(original, firmware: draft.firmware, block: 1))
        #expect(more.peakTorque!.torque > torque.torque)
        #expect(more.points.map(\.speed) == stock.points.map(\.speed))
    }

    @Test func reportIsFast() throws {
        let draft = try draft(breaking: .torque)
        let time = ContinuousClock().measure { _ = Safety.check(draft) }
        print("contrôle de sécurité :", time)
        #if !DEBUG
            #expect(time < .milliseconds(100))
        #endif
    }
}
