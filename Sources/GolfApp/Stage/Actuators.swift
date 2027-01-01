import AppKit
import GolfCore
import SceneKit

/// Bind the moving parts once. No scene traversal or mesh creation while driving the twin.
@MainActor final class Actuators {
    private var lamps: [Lamp: [Emitter]] = [:]
    private var leftArrow: Emitter?
    private var rightArrow: Emitter?
    private var hazard: Emitter?
    private var mainBeam: Emitter?
    private var wipers: [Wiper] = []
    private var locks: [LockPin] = []
    private var last: Twin?
    private var rearFitted: Bool?
    private var exploded = false

    init(model: SCNNode) {
        let sockets = Dictionary(uniqueKeysWithValues: Lamp.allCases.map { ($0.mesh, $0) })
        model.enumerateChildNodes { [self] node, _ in
            if node.geometry == nil, let wiper = Wiper(node) { wipers.append(wiper) }
            guard let name = node.parent?.name, let geometry = node.geometry else { return }
            if name.hasPrefix("Cabin_Door") || name.hasPrefix("Three_Card"), name.hasSuffix("LockPin") {
                locks.append(LockPin(node, in: model, driver: name.contains("LeftFront") || name.contains("CardFront_L")))
            } else if name.hasPrefix("Optic") {
                if name.hasSuffix("Cover") {
                    Emitter.glaze(node)
                    if let emitter = Emitter.diffuser(name), let lamp = sockets[emitter] {
                        let source = Emitter(geometry, lamp: lamp, bulb: false, prism: true)
                        lamps[lamp, default: []].append(source)
                    }
                    return
                }
                let bulb = name.hasSuffix("_Bulb")
                let base = bulb ? String(name.dropLast(5)) : name
                guard let lamp = sockets[base] else { return }
                let source = Emitter(geometry, lamp: lamp, bulb: bulb)
                lamps[lamp, default: []].append(source)
            } else {
                switch name {
                case "Cabin_HazardLens": hazard = Emitter(geometry, .red)
                case "Cabin_Cluster_SignalL": leftArrow = Emitter(geometry, .systemGreen)
                case "Cabin_Cluster_SignalR": rightArrow = Emitter(geometry, .systemGreen)
                case "Cabin_Cluster_MainBeam": mainBeam = Emitter(geometry, .systemBlue)
                default: break
                }
            }
        }
    }

    func update(_ t: Twin, rear: Bool, exploded: Bool) {
        guard last != t || rearFitted != rear || self.exploded != exploded else { return }
        let epoch = CACurrentMediaTime()
        let signalChanged = t.signal != last?.signal || t.confirmation != last?.confirmation
        for (lamp, emitters) in lamps {
            let state = lamp.state(in: t)
            // Restart both sides together when switching from a turn signal to hazards.
            if let last, lamp.state(in: last) == state, !(state == .flashing && signalChanged) { continue }
            for output in emitters { output.apply(state, epoch: epoch) }
        }
        if signalChanged {
            let both = t.signal == .hazard
            let pulse: Lamp.State = t.confirmation ? .steady : .flashing
            leftArrow?.apply(both || t.signal == .left || t.confirmation ? pulse : .off, epoch: epoch)
            rightArrow?.apply(both || t.signal == .right || t.confirmation ? pulse : .off, epoch: epoch)
            hazard?.apply(both ? .flashing : .off, epoch: epoch)
        }
        if t.beam != last?.beam {
            mainBeam?.apply(t.beam == .high ? .steady : .off, epoch: epoch)
        }
        if t.locked != last?.locked || t.driverOnly != last?.driverOnly {
            for pin in locks {
                pin.close(t.locked && !(pin.driver && t.driverOnly), animate: last != nil)
            }
        }
        for wiper in wipers {
            let mode: Twin.Sweep = wiper.rear ? (rear && t.rear ? .intermittent : .off) : t.sweep
            wiper.apply(exploded ? .off : mode, fitted: !wiper.rear || rear, epoch: epoch)
        }
        last = t
        rearFitted = rear
        self.exploded = exploded
    }
}

/// Move the leaf geometry, leaving its parent free for the assembly view.
@MainActor private struct LockPin {
    let node: SCNNode
    let driver: Bool
    let up: SCNVector3
    let down: SCNVector3

    init(_ node: SCNNode, in model: SCNNode, driver: Bool) {
        self.node = node
        self.driver = driver
        up = node.position
        let travel = model.convertVector(SCNVector3(0, 0, -0.013), to: node.parent)
        down = SCNVector3(up.x + travel.x, up.y + travel.y, up.z + travel.z)
    }

    func close(_ closed: Bool, animate: Bool) {
        SCNTransaction.begin()
        SCNTransaction.animationDuration =
            animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.16 : 0
        node.position = closed ? down : up
        SCNTransaction.commit()
    }
}

/// Rotate around each blade’s own spindle, keeping the bind pose and its children intact.
@MainActor private final class Wiper {
    let rear: Bool
    private let pivot: SCNNode
    private let rest: simd_quatf
    private let travel: Float
    private var last: Twin.Sweep?

    init?(_ node: SCNNode) {
        switch node.name {
        case "WiperDriver": travel = -1.42
        case "WiperPassenger": travel = -1.24
        case "WiperRear": travel = 2.76
        default: return nil
        }
        rear = node.name == "WiperRear"
        pivot = node
        rest = node.simdOrientation
        BladeFlex.bind(node, travel: travel)
    }

    func apply(_ speed: Twin.Sweep, fitted: Bool, epoch: CFTimeInterval) {
        if pivot.isHidden == fitted { pivot.isHidden = !fitted }
        guard speed != last else { return }
        last = speed
        pivot.removeAnimation(forKey: "sweep")
        pivot.simdOrientation = rest
        guard speed != .off else { return }

        let end = rest * simd_quatf(angle: travel, axis: [0, 0, 1])
        let stroke = speed == .fast ? 0.30 : 0.58
        let cycle = 2 * stroke + (speed == .intermittent ? 2.60 : 0.045)
        let motion = CAKeyframeAnimation(keyPath: "orientation")
        let park = NSValue(scnVector4: SCNVector4(rest.vector))
        let top = NSValue(scnVector4: SCNVector4(end.vector))
        motion.values = [park, top, park, park]
        motion.keyTimes = [0, NSNumber(value: stroke / cycle), NSNumber(value: 2 * stroke / cycle), 1]
        motion.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 3)
        motion.duration = cycle
        motion.beginTime = epoch
        motion.repeatCount = .infinity
        pivot.addAnimation(motion, forKey: "sweep")
    }
}
