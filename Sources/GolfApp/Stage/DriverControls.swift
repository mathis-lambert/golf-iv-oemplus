import AppKit
import GolfCore
import SceneKit

/// Each part keeps the pivot and rest rotation authored in Blender.
@MainActor struct DriverControls {
    private struct Lever {
        let node: SCNNode
        let rest: simd_quatf
        let axis: SIMD3<Float>
        func setAngle(_ radians: Float) {
            node.simdOrientation = simd_quatf(angle: radians, axis: axis) * rest
        }
    }

    private var brake: [Lever] = []
    private var left: [Lever] = []
    private var right: [Lever] = []

    mutating func register(_ node: SCNNode, name: String) {
        let lever = Lever(node: node, rest: node.simdOrientation, axis: [0, 1, 0])
        if name.hasPrefix("PedalBrake") {
            brake.append(Lever(node: node, rest: node.simdOrientation, axis: [1, 0, 0]))
        } else if name.hasPrefix("StalkLeft") {
            left.append(lever)
        } else if name.hasPrefix("StalkRight") {
            right.append(lever)
        }
    }

    func apply(_ twin: Twin, from previous: Twin?) {
        guard
            previous?.brakes != twin.brakes || previous?.signal != twin.signal || previous?.sweep != twin.sweep
        else { return }
        let indicator: Float =
            switch twin.signal {
            case .left: 0.10
            case .right: -0.10
            default: 0
            }
        let wipe: Float =
            switch twin.sweep {
            case .off: 0
            case .intermittent: -0.10
            case .normal: 0.08
            case .fast: 0.15
            }
        SCNTransaction.begin()
        SCNTransaction.animationDuration =
            previous != nil && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.13 : 0
        for arm in left { arm.setAngle(indicator) }
        for arm in right { arm.setAngle(wipe) }
        for pedal in brake { pedal.setAngle(twin.brakes ? -0.15 : 0) }
        SCNTransaction.commit()
    }
}
