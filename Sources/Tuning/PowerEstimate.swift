import Foundation

/// Rough torque and power at full throttle, computed from the maps. An estimate, never a measurement.
public struct PowerEstimate: Hashable, Sendable {
    public enum Limiter: String, Sendable {
        case demand, torque, smoke
        public var title: String {
            switch self {
            case .demand: "Demande du conducteur"
            case .torque: "Limiteur de couple"
            case .smoke: "Limiteur de fumée"
            }
        }
    }
    public struct Point: Hashable, Sendable, Identifiable {
        /// tr/min
        public let speed: Double
        /// mg per stroke
        public let fuel: Double
        /// Nm
        public let torque: Double
        /// Metric horsepower
        public let power: Double
        /// Absolute mbar asked from the turbo
        public let boost: Double?
        public let limiter: Limiter
        public var id: Double { speed }
    }
    public static let title = "Estimation"
    public static let caution = "Calcul approché à partir des cartes, à pleine charge et au niveau de la mer. Il suppose un moteur sain. Seul un banc de puissance donne une vraie mesure."

    public let points: [Point]
    public var peakTorque: Point? { points.max { $0.torque < $1.torque } }
    public var peakPower: Point? { points.max { $0.power < $1.power } }

    /// Nil when the needed maps are missing.
    public init?(_ calibration: Calibration, firmware: Firmware? = nil, block: Int) {
        let model = EngineModel(calibration, firmware ?? calibration.firmware, block: block)
        guard let demand = model.demand, let limiter = model.limiter,
            let last = [demand.rows.max(), limiter.columns.max()].compactMap({ $0 }).min(), last >= 1_000
        else { return nil }
        points = stride(from: 1_000, through: min(last, 5_000), by: 100).map { speed in
            let wish = demand.value(speed, demand.columns.max() ?? 100)
            let allowed = limiter.value(limiter.rows.max() ?? 1_000, speed)
            var fuel = min(wish, allowed)
            var source: Limiter = wish < allowed ? .demand : .torque
            let boost = model.boost(speed, fuel)
            if let boost {
                let air = boost * TuningLimits.airPerPressure
                let smoke = (model.byAir.map { $0.value(speed, air) } + model.byPressure.map { $0.value(speed, boost) }).min()
                if let smoke, smoke < fuel {
                    fuel = smoke
                    source = .smoke
                }
            }
            let torque = EngineModel.torque(fuel * model.delivery(fuel, speed), speed)
            return Point(
                speed: speed, fuel: fuel, torque: torque, power: torque * speed / 9_549 * 1.35962, boost: boost, limiter: source)
        }
    }
}
