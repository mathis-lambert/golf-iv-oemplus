/// Visual travel in degrees. These are conservative ranges for the mesh.
public struct Airflow: Equatable, Codable, Sendable {
    public enum Zone: String, CaseIterable, Codable, Sendable { case driver, center, passenger }

    public struct Setting: Equatable, Codable, Sendable {
        public var pitch: Double = 0
        public var yaw: Double = 0
        public var opening: Double = 0
        public init() {}
    }

    private var driver = Setting()
    private var center = Setting()
    private var passenger = Setting()

    public init() {}

    public subscript(_ zone: Zone) -> Setting {
        get {
            switch zone {
            case .driver: driver
            case .center: center
            case .passenger: passenger
            }
        }
        set {
            switch zone {
            case .driver: driver = newValue
            case .center: center = newValue
            case .passenger: passenger = newValue
            }
        }
    }

    mutating func set(_ key: String, value: String) -> Bool {
        let path = key.split(separator: ".", omittingEmptySubsequences: false)
        guard path.count == 2, let zone = Zone(rawValue: String(path[0])),
            let degrees = Double(value), degrees.isFinite
        else { return false }
        switch path[1] {
        case "pitch" where (-9...9).contains(degrees): self[zone].pitch = degrees
        case "yaw" where (-15...15).contains(degrees): self[zone].yaw = degrees
        case "opening" where (0...44).contains(degrees): self[zone].opening = degrees
        default: return false
        }
        return true
    }
}
