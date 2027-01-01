import AppKit
import GolfCore
import SceneKit

enum ClusterLamp: String, CaseIterable {
    // Around the tachometer.
    case airbag, trailer, cruise, rearFog, glow, immobilizer
    // Around the speedometer.
    case engine, traction, abs, brake, battery, belt
    // Behind the centre glass, or as messages on the large screen.
    case temperature, pads, fuel, oil, door, washer
    case left, right, beam
    /// Radio station on the centre screen.
    case display

    static let central: Set<ClusterLamp> = [.temperature, .pads, .fuel, .oil, .door, .washer]

    /// Lit by the self-test when the ignition is switched on.
    var tested: Bool {
        switch self {
        case .door, .trailer, .cruise, .rearFog, .left, .right, .beam, .display: false
        default: true
        }
    }

    /// Seconds after the ignition, the red lamps last.
    var release: Double {
        let order: [ClusterLamp] = [.washer, .pads, .fuel, .temperature, .glow, .immobilizer, .traction, .abs, .engine, .brake, .airbag, .belt, .oil, .battery]
        return 1.5 + 0.13 * Double(order.firstIndex(of: self) ?? 0)
    }

    var color: NSColor {
        switch self {
        case .brake, .oil, .battery, .airbag, .belt, .temperature, .door, .display:
            NSColor(srgbRed: 1, green: 0.13, blue: 0.07, alpha: 1)
        case .trailer, .cruise, .left, .right: NSColor(srgbRed: 0.16, green: 0.96, blue: 0.30, alpha: 1)
        case .beam: NSColor(srgbRed: 0.20, green: 0.42, blue: 1, alpha: 1)
        default: NSColor(srgbRed: 1, green: 0.62, blue: 0.10, alpha: 1)
        }
    }

    /// Centre and size in millimetres from the middle of the cluster. Sources in Art/refs-compteur.md.
    var place: (x: Double, y: Double, size: Double) {
        let ring: [SIMD2<Double>] = [[-25, -9], [-25.4, 6.6], [-16, 20.6], [16, 20.6], [24.8, 6.6], [23.6, -9]]
        let tachometer: [ClusterLamp] = [.airbag, .trailer, .cruise, .rearFog, .glow, .immobilizer]
        let speedometer: [ClusterLamp] = [.engine, .traction, .abs, .brake, .battery, .belt]
        let centre: [ClusterLamp] = [.temperature, .pads, .fuel, .oil, .door, .washer]
        if let index = tachometer.firstIndex(of: self) { return (ring[index].x - ClusterUnit.dials, ring[index].y + ClusterUnit.dialY, 8.6) }
        if let index = speedometer.firstIndex(of: self) { return (ring[index].x + ClusterUnit.dials, ring[index].y + ClusterUnit.dialY, 8.6) }
        if let index = centre.firstIndex(of: self) { return (Double(index % 3 - 1) * 15, index < 3 ? 7 : -5.6, 8.8) }
        return switch self {
        case .left: (-48.2, 46.5, 9.4)
        case .right: (48.2, 46.5, 9.4)
        default: (0, 23.8, 6.6)
        }
    }
    /// The dials lie deeper than the plate.
    var depth: Double { Swift.abs(place.x) > 50 ? ClusterUnit.floor + 0.35 : 0.45 }
}

/// Coloured light behind black glass: nothing shows while a lamp is off.
@MainActor final class ClusterIndicators {
    private struct Light {
        let node: SCNNode
        let emission: SCNMaterialProperty
        var state = Lamp.State.off
    }
    private var lights = [ClusterLamp: Light]()
    private static let level: CGFloat = 2

    init(on panel: SCNNode) {
        for lamp in ClusterLamp.allCases where lamp != .display {
            let (x, y, size) = lamp.place
            // Room for the halo around the pictogram.
            let side = size * 2
            let glass = ClusterUnit.glow(ClusterArt.shared.lamps[lamp]!)
            let plane = SCNPlane(width: side, height: side)
            plane.firstMaterial = glass
            let node = SCNNode(geometry: plane)
            node.name = "Display." + lamp.rawValue
            node.position = SCNVector3(x, y, lamp.depth)
            node.renderingOrder = 6
            node.castsShadow = false
            node.isHidden = true
            panel.addChildNode(node)
            lights[lamp] = Light(node: node, emission: glass.emission)
        }
    }

    func apply(_ lit: Set<ClusterLamp>, flashing: Set<ClusterLamp>, check: Bool, central: Bool) {
        let epoch = CACurrentMediaTime()
        for (lamp, light) in lights {
            let state: Lamp.State = flashing.contains(lamp) ? .flashing : lit.contains(lamp) ? .steady : .off
            let testing = check && lamp.tested && (central || !ClusterLamp.central.contains(lamp))
            guard state != light.state || testing else { continue }
            lights[lamp]?.state = state
            light.node.isHidden = state == .off && !testing
            light.emission.removeAllAnimations()
            light.emission.intensity = state == .steady ? Self.level : 0
            if state == .flashing {
                // Same beat as the lamps outside, see Emitter.
                let pulse = CAKeyframeAnimation(keyPath: "intensity")
                pulse.values = [0, Self.level, Self.level, 0, 0]
                pulse.keyTimes = [0, 0.06, 0.49, 0.57, 1]
                pulse.duration = 0.70
                pulse.beginTime = epoch
                pulse.repeatCount = .infinity
                light.emission.addAnimation(pulse, forKey: "indicator")
            } else if testing {
                let end = lamp.release
                let test = CAKeyframeAnimation(keyPath: "intensity")
                test.values = [0, Self.level, Self.level, light.emission.intensity]
                test.keyTimes = [0, NSNumber(value: 0.09 / end), NSNumber(value: 1 - 0.16 / end), 1]
                test.duration = end
                test.beginTime = epoch
                light.emission.addAnimation(test, forKey: "test")
            }
        }
    }

    /// Lamps that are out cost nothing once the self-test is over.
    func settle() { for light in lights.values { light.node.isHidden = light.state == .off } }
}
