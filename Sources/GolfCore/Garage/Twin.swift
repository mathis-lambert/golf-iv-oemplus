/// Volatile state, deliberately disconnected from the K-line connector.
public struct Twin: Codable, Equatable, Sendable {
    public enum Signal: String, CaseIterable, Codable, Sendable { case off, left, right, hazard }
    public enum Beam: String, CaseIterable, Codable, Sendable { case off, parking, low, high }
    public enum Sweep: String, CaseIterable, Codable, Sendable { case off, intermittent, normal, fast }
    var openings: [String: Int]?
    public var airflow = Airflow()
    public var signal = Signal.off
    public var beam = Beam.off
    public var sweep = Sweep.off
    public var rear = false
    public var brakes = false
    public var reverse = false
    public var fog = false
    public var rearFog = false
    /// Explicit bench settings win over the normal vehicle circuits until released.
    public private(set) var lamps = [String: Bool]()
    public var cabin = false
    public var inside = false
    public var night = false
    public var preview = false
    public var ignition = true
    public var locked = false
    public var driverOnly = false
    /// Steady pulse for a timed remote-control acknowledgement, independent of the stalk.
    public var confirmation = false
    public init() {}

    public mutating func set(_ lamp: Lamp, lit: Bool?) {
        lamps[lamp.id] = lit
    }

    private mutating func testLamp(_ key: String, _ value: String) -> Bool {
        guard ["on", "off", "auto"].contains(value) else { return false }
        let target = key.dropFirst("lamp.".count)
        let list = Lamp.allCases.filter { target == "all" || $0.id == target }
        guard !list.isEmpty else { return false }
        for lamp in list { set(lamp, lit: value == "auto" ? nil : value == "on") }
        return true
    }

    public mutating func command(_ key: String, _ value: String) -> Bool {
        if key.hasPrefix("door.") { return moveDoor(key, value) }
        if key.hasPrefix("lamp.") { return testLamp(key, value) }
        if key.contains(".") { return airflow.set(key, value: value) }
        switch key {
        case "beam":
            guard let v = Beam(rawValue: value) else { return false }
            beam = v
        case "signal":
            guard let v = Signal(rawValue: value) else { return false }
            signal = v
        case "sweep":
            guard let v = Sweep(rawValue: value) else { return false }
            sweep = v
        default:
            guard value == "on" || value == "off" else { return false }
            let enabled = value == "on"
            switch key {
            case "rear": rear = enabled
            case "brakes": brakes = enabled
            case "reverse": reverse = enabled
            case "fog": fog = enabled
            case "rearFog": rearFog = enabled
            case "locked":
                locked = enabled
                driverOnly = false
            case "driverOnly":
                driverOnly = enabled
                if enabled { locked = true }
            case "cabin": cabin = enabled
            case "inside": inside = enabled
            case "night": night = enabled
            case "ignition": ignition = enabled
            default: return false
            }
        }
        return true
    }
}
