import Foundation

/// What a trip adds up to, one reading after the other. Nothing here is stored: the readings are.
public struct TripSummary: Sendable {
    public private(set) var extremes = [DriveSignal: ClosedRange<Double>]()
    public private(set) var kilometres = 0.0
    /// Seconds covered by two close speed readings.
    public private(set) var measured = 0.0
    /// Seconds until the coolant reached working temperature, for a cold start.
    public private(set) var warmup: Int?
    public private(set) var sprint = DriveTimer(from: 0, to: 100)
    public private(set) var overtake = DriveTimer(from: 80, to: 120)
    public private(set) var last: DriveSample?

    /// Below this coolant temperature the engine is spared.
    public static let warm = 70.0
    /// Normal air pressure in kPa, zero of the boost figures.
    public static let air = 101.3

    private var cold: Int?

    public init() {}
    public init(_ samples: [DriveSample]) { for sample in samples { add(sample) } }

    public var mean: Double? { measured > 0 ? kilometres / measured * 3_600 : nil }
    public var topSpeed: Double? { extremes[.speed]?.upperBound }
    /// Highest pressure above normal air, in bar.
    public var boost: Double? { extremes[.pressure].map { ($0.upperBound - Self.air) / 100 } }

    public mutating func add(_ sample: DriveSample) {
        if let last, sample.second <= last.second { return }
        for signal in sample.signals {
            guard let value = sample[signal] else { continue }
            let range = extremes[signal] ?? value...value
            extremes[signal] = min(range.lowerBound, value)...max(range.upperBound, value)
        }
        // A long silence says nothing about the road covered.
        if let last, let before = last[.speed], let speed = sample[.speed], sample.second - last.second <= 5 {
            let gap = Double(sample.second - last.second)
            kilometres += (before + speed) / 2 * gap / 3_600
            measured += gap
        }
        if let coolant = sample[.coolant] {
            if coolant < Self.warm { cold = cold ?? sample.second }
            else if let cold, warmup == nil { warmup = sample.second - cold }
        }
        sprint.add(sample)
        overtake.add(sample)
        last = sample
    }
}
