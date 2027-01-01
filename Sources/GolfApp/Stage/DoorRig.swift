import AppKit
import GolfCore
import SceneKit

/// One hinge per side and row. All movable parts inherit the same rigid transform.
/// Three-door rear trim and fixed quarter glazing never move.
@MainActor final class DoorRig {
    private var pivots = [Door: SCNNode]()
    private var angles = [Door: Int]()

    init(model: SCNNode) {
        var movable: [(SCNNode, Door)] = []
        model.enumerateChildNodes { mesh, _ in
            guard mesh.geometry != nil, let obj = mesh.parent, let name = obj.name,
                let frame = obj.parent, frame === model || frame.name == "root"
            else { return }
            let center = mesh.convertPosition(mesh.boundingSphere.center, to: model)
            if let door = Self.door(name, center: center) {
                movable.append((obj, door))
            }
        }
        for door in Door.allCases {
            let axis = SCNNode()
            axis.name = "hinge." + door.rawValue
            axis.position = SCNVector3(door.left ? 0.790 : -0.790, door.front ? -0.675 : 0.405, 0)
            model.addChildNode(axis)
            pivots[door] = axis
        }
        for (obj, door) in movable {
            guard let axis = pivots[door], obj.parent !== axis else { continue }
            let world = obj.simdWorldTransform
            axis.addChildNode(obj)
            obj.simdWorldTransform = world
        }
    }

    private static func door(_ name: String, center: SCNVector3) -> Door? {
        let back: Bool
        if name.hasPrefix("WingMirror_") {
            back = false
        } else if name.hasPrefix("Cabin_Door") {
            back = name.contains("Rear")
        } else if name.hasPrefix("FiveStrip_") || name.hasPrefix("ThreeStrip_") {
            back = center.y > 0.38
        } else if name.hasPrefix("Five_") || name.hasPrefix("Three_") {
            guard ["_Door", "_Card", "_Handle", "_Windows"].contains(where: name.contains) else { return nil }
            back = name.contains("Rear")
        } else {
            return nil
        }
        if back && name.hasPrefix("Three") { return nil }
        return back ? (center.x > 0 ? .rl : .rr) : (center.x > 0 ? .fl : .fr)
    }

    func apply(_ twin: Twin, five: Bool, exploded: Bool) {
        for (door, axis) in pivots {
            let value = !exploded && (door.front || five) ? twin[door] : 0
            let previous = angles[door] ?? 0
            guard previous != value else { continue }
            let animate =
                !exploded && abs(previous - value) > 10
                && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            SCNTransaction.begin()
            SCNTransaction.disableActions = !animate
            SCNTransaction.animationDuration = animate ? 0.34 : 0
            SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            axis.eulerAngles.z = (door.left ? -1 : 1) * CGFloat(value) * .pi / 180
            SCNTransaction.commit()
            angles[door] = value
        }
    }

    static func hit(_ node: SCNNode) -> Door? {
        var current: SCNNode? = node
        while let n = current {
            if let name = n.name, name.hasPrefix("hinge.") {
                return Door(rawValue: String(name.dropFirst(6)))
            }
            current = n.parent
        }
        return nil
    }
}
