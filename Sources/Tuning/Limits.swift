import Foundation

/// Every threshold used by the safety checks, with where it comes from.
public enum TuningLimits {
    // Published value 17 (power estimation tool), guides give 17 to 18.
    public static let smokeBlock = 17.0
    public static let smokeWarning = 18.0
    // Cautious choice around the 285 Nm of the AJM (SSP 209).
    public static let torqueWarning = 300.0
    public static let torqueBlock = 330.0
    // Cautious choice, no published value.
    public static let boostMargin = 100.0
    public static let boostCeiling = 2_350.0
    // A guide keeps about 50 mbar between target and cutoff.
    public static let cutoffMargin = 50.0
    // Cautious choice, no published value.
    public static let advanceWarning = 1.0
    public static let advanceBlock = 2.0
    // Cautious choice, no published value.
    public static let dutyWarning = 10.0
    public static let dutyBlock = 20.0
    // Cautious choice: a step compared with the steepest original step of the same map.
    public static let slopeWarning = 1.25
    public static let slopeBlock = 2.0
    // Cautious choice, in mg per stroke above the original excess.
    public static let demandExcess = 5.0

    // Cautious choices for the shape of the maps, no published value.
    /// Extra fuel at full pedal, in mg per stroke. Less pedal allows less.
    public static let pedalRaise = 20.0
    /// Part of the original duration.
    public static let durationShift = 0.1
    /// Air pressure under which the boost limit is never raised, about 3 000 m.
    public static let thinAir = 700.0

    // Published estimate: 6 Nm per mg per stroke, with a loss at high speed.
    public static let torquePerFuel = 6.0
    static let efficiency: [(speed: Double, part: Double)] = [(2_000, 1), (2_500, 0.98), (3_000, 0.96), (3_500, 0.83), (4_000, 0.75)]

    // Cautious choice from the ideal gas law: 1.9 l four-cylinder, charge at 50 °C, 85 % filled.
    static let airPerPressure = 0.85 * 1_896e-6 / 4 * 100 / (287 * 323.15) * 1e6
}

/// Turbochargers with a published ceiling.
public enum Turbocharger: String, Codable, CaseIterable, Sendable {
    case unknown, vnt15, gt1749vb
    public var title: String {
        switch self {
        case .unknown: "Je ne sais pas"
        case .vnt15: "VNT15 ou GT1749V"
        case .gt1749vb: "GT1749VB (moteur 150 ch)"
        }
    }
    public var note: String {
        switch self {
        case .unknown: "Plafond prudent : 100 mbar de plus que l’origine, jamais plus de 2 350 mbar absolus."
        case .vnt15: "Un guide donne 1,25 bar au-dessus de l’atmosphère, soit environ 2 250 mbar absolus."
        case .gt1749vb: "Un guide donne environ 2 650 mbar absolus. Lis la plaque du turbo avant de choisir."
        }
    }
    func ceiling(original: Double) -> Double {
        let cautious = min(original + TuningLimits.boostMargin, TuningLimits.boostCeiling)
        switch self {
        case .unknown: return cautious
        case .vnt15: return min(cautious, 2_250)
        case .gt1749vb: return 2_650
        }
    }
}
