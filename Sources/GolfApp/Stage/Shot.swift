import Foundation
import GolfCore
import simd

/// A camera position around a point. The nose of the car faces +Z, the driver sits on +X.
struct Shot: Equatable {
    var target: SIMD3<Double>
    /// Turn around the car, 0 in front of the nose, positive towards the driver side.
    var yaw: Double
    var pitch: Double
    var distance: Double
    /// Vertical, in degrees.
    var field: Double
    var inside = false

    init(_ target: SIMD3<Double>, yaw: Double, pitch: Double, distance: Double, field: Double = 30) {
        self.target = target
        self.yaw = yaw
        self.pitch = pitch
        self.distance = distance
        self.field = field
    }

    /// Seen from a point of the cabin.
    init(from eye: SIMD3<Double>, to target: SIMD3<Double>, field: Double) {
        let arm = eye - target
        self.init(
            target, yaw: atan2(arm.x, arm.z), pitch: asin(arm.y / length(arm)), distance: length(arm), field: field)
        inside = true
    }

    var eye: SIMD3<Double> {
        target + distance * SIMD3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
    }

    static let hero = Shot([0, 0.62, 0], yaw: 0.72, pitch: 0.13, distance: 7.6)
    static let rear = Shot([0, 0.66, 0], yaw: 2.55, pitch: 0.16, distance: 7.4)
    static let profile = Shot([0, 0.66, 0], yaw: .pi / 2, pitch: 0.05, distance: 8)
    static let nose = Shot([0, 0.62, 1.5], yaw: 0.32, pitch: 0.12, distance: 4.4)
    static let wheel = Shot([0.74, 0.34, 1.25], yaw: 1.18, pitch: 0.08, distance: 2.7)
    static let above = Shot([0, 0.55, 0], yaw: 0.9, pitch: 0.52, distance: 8.4)
    static let driver = Shot(from: [0.33, 1.09, -0.33], to: [0.2, 0.82, 0.4], field: 52)
    static let gauges = Shot(from: [0.32, 0.982, 0.0], to: [0.32, 0.868, 0.38], field: 38)
    static let dashboard = Shot(from: [0.10, 1.05, -0.45], to: [0, 0.79, 0.42], field: 52)
    static let wheelRim = Shot(from: [0.30, 1.04, -0.22], to: [0.32, 0.82, 0.3], field: 50)
    static let console = Shot(from: [0.08, 0.93, -0.14], to: [0, 0.74, 0.40], field: 42)
}

extension Zone {
    /// Point of the car carried by the marker.
    var anchor: SIMD3<Double> {
        switch self {
        case .engine: [0, 0.93, 1.38]
        case .turbo: [-0.22, 0.86, 1.25]
        case .injection: [0.18, 0.93, 1.42]
        case .exhaust: [0.35, 0.28, -1.95]
        case .battery: [0.48, 0.90, 1.45]
        case .gearbox: [0.38, 0.55, 1.35]
        case .frontLeft: [0.86, 0.34, 1.25]
        case .frontRight: [-0.86, 0.34, 1.25]
        case .rearLeft: [0.86, 0.34, -1.25]
        case .rearRight: [-0.86, 0.34, -1.25]
        case .doorFrontLeft: [0.86, 0.88, -0.12]
        case .doorFrontRight: [-0.86, 0.88, -0.12]
        case .doorRearLeft: [0.86, 0.90, -0.92]
        case .doorRearRight: [-0.86, 0.90, -0.92]
        case .tailgate: [0, 1.02, -1.98]
        case .tank: [-0.80, 0.86, -1.45]
        case .lights: [0.56, 0.68, 1.92]
        case .cluster: [0.32, 0.875, 0.40]
        case .console: [0, 0.75, 0.42]
        case .pedals: [0.35, 0.45, 0.44]
        case .comfort, .cabin: [0.1, 0.86, 0.42]
        case .cooling: [-0.15, 0.80, 1.78]
        case .windscreen: [0, 1.16, 0.72]
        case .roof: [0, 1.43, -0.35]
        case .bumperFront: [-0.45, 0.42, 1.98]
        case .bumperRear: [-0.40, 0.45, -2.02]
        case .underbody: [0.80, 0.20, 0]
        case .steering: [0.32, 0.80, 0.24]
        case .seats: [0.32, 0.62, -0.42]
        case .climate: [-0.28, 0.80, 0.46]
        }
    }

    var shot: Shot {
        switch self {
        case .engine, .turbo, .injection, .battery, .gearbox, .cooling:
            Shot([0, 0.72, 1.3], yaw: anchor.x < 0 ? -0.5 : 0.5, pitch: 0.36, distance: 4.4)
        case .exhaust, .tailgate, .bumperRear: Shot([0, 0.7, -1.5], yaw: 2.75, pitch: 0.12, distance: 4.8)
        case .frontLeft: .wheel
        case .frontRight: Shot([-0.74, 0.34, 1.25], yaw: -1.18, pitch: 0.08, distance: 2.7)
        case .rearLeft: Shot([0.74, 0.34, -1.25], yaw: 1.9, pitch: 0.08, distance: 2.7)
        case .rearRight: Shot([-0.74, 0.34, -1.25], yaw: -1.9, pitch: 0.08, distance: 2.7)
        case .doorFrontLeft, .doorRearLeft: Shot([0.6, 0.75, -0.4], yaw: 1.35, pitch: 0.14, distance: 5)
        case .doorFrontRight, .doorRearRight: Shot([-0.6, 0.75, -0.4], yaw: -1.35, pitch: 0.14, distance: 5)
        case .tank: Shot([-0.6, 0.75, -1.3], yaw: -2.0, pitch: 0.14, distance: 4)
        case .lights, .bumperFront: .nose
        case .windscreen, .roof: .above
        case .underbody: .hero
        case .cluster: .gauges
        case .console: .console
        case .pedals, .comfort, .cabin, .steering, .seats, .climate: .dashboard
        }
    }
}

extension Module {
    var symbol: String {
        switch self {
        case .engine: "engine.combustion"
        case .gearbox: "gearshift.layout.sixspeed"
        case .abs: "abs.brakesignal"
        case .hvac: "air.conditioner.horizontal"
        case .airbags: "exclamationmark.shield"
        case .cluster: "gauge.with.dots.needle.50percent"
        case .gateway: "point.3.connected.trianglepath.dotted"
        case .traction: "4.circle"
        case .immobilizer: "key"
        case .locking: "car.top.door.front.left.open"
        case .navigation: "location"
        case .comfort: "car.window.right"
        case .xenon: "headlight.high.beam"
        case .radio: "radio"
        }
    }
}
