import Foundation

/// Generic engine measurements, OBD service 01.
public enum DriveSignal: String, Codable, Sendable, CaseIterable {
    case rpm, speed, coolant, pressure, intake, flow, load, throttle, volts

    public var title: String {
        switch self {
        case .rpm: "Régime"
        case .speed: "Vitesse"
        case .coolant: "Liquide de refroidissement"
        case .pressure: "Pression d’admission"
        case .intake: "Température d’air"
        case .flow: "Débit d’air"
        case .load: "Charge calculée"
        case .throttle: "Position du papillon"
        case .volts: "Tension"
        }
    }

    public var unit: String {
        switch self {
        case .rpm: "tr/min"
        case .speed: "km/h"
        case .coolant, .intake: "°C"
        case .pressure: "kPa abs."
        case .flow: "g/s"
        case .load, .throttle: "%"
        case .volts: "V"
        }
    }

    public var pid: UInt8? {
        switch self {
        case .rpm: 0x0C
        case .speed: 0x0D
        case .coolant: 0x05
        case .pressure: 0x0B
        case .intake: 0x0F
        case .flow: 0x10
        case .load: 0x04
        case .throttle: 0x11
        case .volts: nil
        }
    }

    public var range: ClosedRange<Double> {
        switch self {
        case .rpm: 0...16383.75
        case .speed, .pressure: 0...255
        case .coolant, .intake: -40...215
        case .flow: 0...655.35
        case .load, .throttle: 0...100
        case .volts: 0...36
        }
    }

    public var decimalPlaces: Int { self == .volts || self == .flow ? 1 : 0 }

    public func decode(_ bytes: [UInt8]) throws -> Double {
        guard pid != nil, bytes.count == (self == .rpm || self == .flow ? 2 : 1)
        else { throw LinkError.malformed }
        let a = Double(bytes[0])
        switch self {
        case .rpm: return (a * 256 + Double(bytes[1])) / 4
        case .flow: return (a * 256 + Double(bytes[1])) / 100
        case .load, .throttle: return a * 100 / 255
        case .intake, .coolant: return a - 40
        case .speed, .pressure: return a
        case .volts: throw LinkError.unsupported
        }
    }
}

public struct DriveSample: Codable, Equatable, Sendable, Identifiable {
    public let second: Int
    public var id: Int { second }
    private var values: [String: Double]
    public subscript(_ signal: DriveSignal) -> Double? { values[signal.rawValue] }

    public init(second: Int, values: [DriveSignal: Double]) {
        self.second = second
        self.values = Dictionary(uniqueKeysWithValues: values.map { ($0.key.rawValue, $0.value) })
    }

    public init(second: Int, simulated s: Sample) {
        self.init(second: second, values: [
            .rpm: s.rpm, .speed: s.speed, .coolant: s.coolant, .intake: s.intake,
            .pressure: s.pressure, .flow: s.flow, .load: s.load, .volts: s.volts,
        ])
    }

    public var signals: [DriveSignal] { DriveSignal.allCases.filter { self[$0] != nil } }
    public var valid: Bool {
        (0...86400).contains(second) && !values.isEmpty && signals.count == values.count
            && signals.allSatisfy { signal in signal.range.contains(self[signal]!) }
    }
}

public struct DriveStatistics: Sendable {
    public let minimum: Double
    public let maximum: Double
    public let mean: Double
    public let peakAt: Int
    public let count: Int

    public init?(_ samples: [DriveSample], signal: DriveSignal) {
        let series = samples.compactMap { point in point[signal].map { (point.second, $0) } }
        guard let peak = series.max(by: { $0.1 < $1.1 }), let low = series.map(\.1).min() else { return nil }
        minimum = low
        maximum = peak.1
        peakAt = peak.0
        count = series.count
        mean = series.reduce(0.0) { $0 + $1.1 } / Double(count)
    }
}
