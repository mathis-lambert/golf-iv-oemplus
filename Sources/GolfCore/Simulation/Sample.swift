import Foundation

/// Measurements of the demonstration car at one instant.
public struct Sample: Codable, Sendable, Identifiable, Equatable {
    public let id: Int
    public let rpm, speed, coolant, intake, pressure, flow, load, volts: Double

    public init(
        id: Int = 0, rpm: Double, speed: Double, coolant: Double, intake: Double = 25, pressure: Double = 101,
        flow: Double = 0, load: Double = 0, volts: Double = 14
    ) {
        self.id = id
        self.rpm = rpm
        self.speed = speed
        self.coolant = coolant
        self.intake = intake
        self.pressure = pressure
        self.flow = flow
        self.load = load
        self.volts = volts
    }

    public static func make(_ scenario: Scenario, time t: Double) -> Sample {
        guard scenario == .road else {
            return Sample(
                id: Int(t), rpm: 903 + 9 * sin(t), speed: 0, coolant: 88 + 1.4 * sin(t / 30), intake: 28,
                pressure: 101, flow: 18, load: 19, volts: 14.1 + 0.08 * sin(t / 5))
        }
        let road = Road.at(t)
        // The turbo answers late.
        let boost = stride(from: 0.0, through: 1.2, by: 0.3).map { Road.at(max(0, t - $0)).boost }.reduce(0, +) / 5
        let pressure = 101 + boost
        return Sample(
            id: Int(t), rpm: road.rpm + 9 * sin(t * 1.7), speed: road.speed,
            coolant: 89 - 27 * exp(-max(0, t) / 25) + 0.8 * sin(t / 30), intake: 24 + boost / 9,
            pressure: pressure, flow: road.rpm / 120 * 1.9 * pressure / 101,
            load: road.load, volts: 14.1 + 0.08 * sin(t / 5))
    }
}

/// A loop of 110 seconds: red light, full acceleration, traffic, overtaking, town, next red light.
private struct Road {
    var speed, rpm, load: Double
    var boost: Double { 112 * load / 100 * min(1, max(0, (rpm - 1_050) / 1_300)) }

    /// Time, km/h, engine speed for one km/h in this gear, load on the way to the next line.
    private static let steps: [(time: Double, speed: Double, gear: Double, load: Double)] = [
        (0, 0, 125, 19), (4, 0, 125, 88), (6, 30, 125, 12), (6.5, 29, 68, 97), (9, 58, 68, 12), (9.5, 57, 43, 100),
        (13.5, 92, 43, 12), (14, 91, 31, 98), (15.6, 104, 31, 25), (17, 102, 24, 34), (30, 100, 24, 4), (40, 72, 24, 30),
        (46, 72, 31, 100), (57, 126, 31, 22), (58, 124, 24, 46), (70, 121, 24, 3), (78, 88, 24, 2), (79, 84, 31, 2),
        (86, 50, 43, 24), (96, 50, 43, 0), (100, 24, 43, 0), (101, 18, 68, 0), (104, 0, 68, 19), (110, 0, 125, 19),
    ]

    static func at(_ time: Double) -> Road {
        let t = max(0, time).truncatingRemainder(dividingBy: 110)
        let next = steps.firstIndex { $0.time > t } ?? steps.count - 1
        let a = steps[next - 1], b = steps[next]
        let part = (t - a.time) / (b.time - a.time)
        let speed = a.speed + (b.speed - a.speed) * part
        return Road(speed: speed, rpm: max(903, speed * (a.gear + (b.gear - a.gear) * part)), load: a.load)
    }
}
