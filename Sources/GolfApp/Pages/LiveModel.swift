import GolfCore
import SwiftUI

enum LiveLayout: Int, CaseIterable {
    case dials = 1, engine, timer
    var title: String {
        switch self {
        case .dials: "Compteurs"
        case .engine: "Moteur"
        case .timer: "Chrono"
        }
    }
    var symbol: String {
        switch self {
        case .dials: "gauge.with.dots.needle.67percent"
        case .engine: "engine.combustion"
        case .timer: "stopwatch"
        }
    }
}

/// What a trip adds up to while it runs. Best times last as long as the application.
@Observable @MainActor
final class LiveModel {
    /// Seconds without a reading before the figures are shown as interrupted.
    static var patience = 3.0
    static var layout = LiveLayout.dials
    private static var records = [String: DriveTimer.Result]()

    var layout = LiveModel.layout { didSet { LiveModel.layout = layout } }
    var chosen = DriveSignal.pressure
    var stale = false
    /// Needles run once to the end of their scale when the instruments wake up.
    var sweeping = false
    private(set) var trip = TripSummary()
    var sprint: DriveTimer { trip.sprint }
    var overtake: DriveTimer { trip.overtake }
    var extremes: [DriveSignal: ClosedRange<Double>] { trip.extremes }
    private var id: UUID?

    func follow(_ run: DriveRun?) {
        guard let run else { return }
        if run.header.id != id {
            id = run.header.id
            trip = TripSummary()
            stale = false
        }
        let known = trip.last?.second ?? -1
        for point in run.samples.reversed().prefix(while: { $0.second > known }).reversed() { trip.add(point) }
        let demo = run.header.simulation != nil
        keep(sprint, demo)
        keep(overtake, demo)
    }

    /// The demonstration car never competes with the real one.
    private func key(_ timer: DriveTimer, _ demo: Bool) -> String { "\(timer.from) \(timer.to) \(demo)" }
    private func keep(_ timer: DriveTimer, _ demo: Bool) {
        guard let best = timer.best else { return }
        let key = key(timer, demo)
        if best.seconds < Self.records[key]?.seconds ?? .infinity { Self.records[key] = best }
    }
    func best(_ timer: DriveTimer, demo: Bool) -> DriveTimer.Result? { Self.records[key(timer, demo)] }
}

enum LiveAlert: CaseIterable {
    case cold, hot, redline, silent

    var symbol: String {
        switch self {
        case .cold: "snowflake"
        case .hot: "thermometer.high"
        case .redline: "gauge.with.dots.needle.100percent"
        case .silent: "cable.connector.slash"
        }
    }
    var color: Color {
        switch self {
        case .cold: Color(hex: 0x5AC8FF)
        case .hot, .redline: Theme.needle
        case .silent: Color(hex: 0xFFB637)
        }
    }
    func text(_ sample: DriveSample?) -> String {
        switch self {
        case .cold: "Moteur froid, ménage-le"
        case .hot: "Surchauffe, arrête-toi"
        case .redline: "Zone rouge"
        case .silent: "Mesures interrompues"
        }
    }
    static func active(_ sample: DriveSample?, red: Double, stale: Bool) -> Set<LiveAlert> {
        guard let sample else { return [] }
        // An old figure must not raise an alarm of its own.
        if stale { return [.silent] }
        var found = Set<LiveAlert>()
        if let coolant = sample[.coolant] {
            if coolant.rounded() < TripSummary.warm { found.insert(.cold) }
            if coolant > 105 { found.insert(.hot) }
        }
        if let rpm = sample[.rpm], rpm >= red { found.insert(.redline) }
        return found
    }
}

/// How a measurement is written and coloured on the night instruments.
extension DriveSignal {
    /// Most petrol engines of the Golf IV breathe without a turbo.
    func brief(diesel: Bool) -> String {
        switch self {
        case .coolant: "Liquide"
        case .pressure: diesel ? "Turbo" : "Admission"
        case .flow: "Débit d’air"
        case .intake: "Air admis"
        case .load: "Charge"
        case .throttle: "Papillon"
        default: title
        }
    }
    var symbol: String {
        switch self {
        case .rpm: "gauge.with.dots.needle.67percent"
        case .speed: "speedometer"
        case .coolant: "thermometer.medium"
        case .pressure: "fan"
        case .intake: "thermometer.snowflake"
        case .flow: "wind"
        case .load: "bolt.horizontal"
        case .throttle: "pedal.accelerator"
        case .volts: "minus.plus.batteryblock"
        }
    }
    var tint: Color {
        switch self {
        case .rpm, .speed: Theme.glow
        case .coolant: Color(hex: 0x5AC8FF)
        case .pressure: Color(hex: 0xFF7A4D)
        case .intake: Color(hex: 0x4FE0C4)
        case .flow: Color(hex: 0x7F9BFF)
        case .load: Color(hex: 0xC08BFF)
        case .throttle: Color(hex: 0x8BE58F)
        case .volts: Color(hex: 0xFFC24B)
        }
    }
    /// Pressure is read against standard air, the way a boost gauge shows it.
    func shown(_ value: Double) -> Double { self == .pressure ? (value - TripSummary.air) / 100 : value }
    var shownUnit: String { self == .pressure ? "bar" : unit }
    func text(_ value: Double?) -> String {
        guard let value else { return "–" }
        if self == .rpm { return Int(value.rounded()).grouped }
        let places = self == .pressure ? 2 : decimalPlaces
        let number = shown(value)
        // No "minus zero".
        let zero = abs(number) < 0.5 / pow(10, Double(places))
        return (zero ? 0 : number).formatted(.number.precision(.fractionLength(places)).locale(fr))
    }
    /// Ends of the bar, in the unit shown.
    func scale(diesel: Bool) -> ClosedRange<Double> {
        switch self {
        case .rpm: 0...(diesel ? 6_000 : 8_000)
        case .speed: 0...240
        case .coolant: 0...130
        case .pressure: diesel ? -0.5...1.5 : -1...1.5
        case .intake: -20...100
        case .flow: 0...(diesel ? 150 : 200)
        case .load, .throttle: 0...100
        case .volts: 10...16
        }
    }
    func share(_ value: Double, diesel: Bool) -> Double {
        let scale = scale(diesel: diesel)
        return min(1, max(0, (shown(value) - scale.lowerBound) / (scale.upperBound - scale.lowerBound)))
    }
}

/// Names for what a passenger hears or sees, one click each.
enum LiveMark: String, CaseIterable {
    case noise = "Bruit", jerk = "À-coup", smoke = "Fumée", lamp = "Voyant"
    var symbol: String {
        switch self {
        case .noise: "ear"
        case .jerk: "waveform.path.ecg"
        case .smoke: "smoke"
        case .lamp: "exclamationmark.triangle"
        }
    }
}
