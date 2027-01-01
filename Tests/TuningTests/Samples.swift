import Foundation

@testable import Tuning

/// Analysed once, shared by every test.
enum Samples {
    static let ajm = try! Calibration(SyntheticImage.make())
    static let asz = try! Calibration(SyntheticImage.make(.asz))
    static let first = try! Calibration(SyntheticImage.make(.ajm, variant: .rev1))
    static let y2002 = try! Calibration(SyntheticImage.make(.ajm, variant: .y2002))

    static func project(_ original: Calibration = ajm) -> Project { Project(name: "Essai", original: original) }

    /// Changes a sample, then makes its checksums right again.
    static func altered(_ variant: ChecksumVariant = .rev2, _ change: (inout Firmware) -> Void) -> Calibration {
        var firmware = variant == .rev1 ? first.firmware : ajm.firmware
        change(&firmware)
        SyntheticImage.seal(&firmware, variant)
        return Calibration(firmware)
    }
}

extension Calibration {
    func the(_ kind: MapKind, _ block: Int = 1, index: Int = 0) -> CalibrationMap { map(kind, in: block, index: index)! }
}

extension CellRange {
    static func at(_ row: Int, _ column: Int) -> CellRange { .init(MapCell(row: row, column: column)) }
}

extension SafetyReport {
    func has(_ rule: SafetyFinding.Rule, _ severity: SafetyFinding.Severity) -> Bool {
        findings.contains { $0.rule == rule && $0.severity == severity }
    }
}
