import AppKit
import SceneKit
import GolfCore

enum AssemblyGroup: CaseIterable {
    case shell, doors, front, rear, glass, optics, wheels, interior
}

enum WheelCorner: String, CaseIterable {
    case fl = "FL"
    case fr = "FR"
    case rl = "RL"
    case rr = "RR"
    var left: Bool { self == .fl || self == .rl }
    var front: Bool { self == .fl || self == .fr }
}

struct AssemblyState: Equatable {
    var amount = 0.0
    var solo: AssemblyGroup? {
        didSet {
            if solo != .optics { optic = nil }
            if solo != .wheels { corner = nil }
            if solo != .interior { dashboard = nil }
        }
    }
    var corner: WheelCorner?
    var optic: OpticalAssembly?
    var dashboard: DashboardPart?
    var active: Bool { fraction > 0 || solo != nil }
    var fraction: Double { amount.isFinite ? min(1, max(0, amount)) : 0 }
}

/// The USDZ root uses metres, Z up, nose along −Y and driver on +X.
/// Keep the geometry nodes under the control of the configurator.
@MainActor final class Assembly {
    private struct Part {
        let node: SCNNode
        let group: AssemblyGroup
        let corner: WheelCorner?
        let optic: OpticalAssembly?
        let opticalTravel: SCNVector3
        let rest: SCNVector3
        let offset: SCNVector3
        let rim: Configuration.Rims?
        let stretch: CGFloat?
        let bolt: Bool
        let spacerScale: CGFloat?
        let wheelCentering: SCNVector3
        let wheelTravel: SCNVector3
        let dashboard: DashboardPart?
        let separation: SCNVector3
        let opacity: CGFloat
    }

    private var parts = [Part]()
    private var previous = AssemblyState()
    private var fitment: Fitment?
    private var rims: Configuration.Rims?

    init(model: SCNNode) {
        var seen = Set<ObjectIdentifier>()
        model.enumerateChildNodes { [self] mesh, _ in
            guard mesh.geometry != nil, mesh.name?.hasPrefix("Display.") != true,
                let object = mesh.parent, object !== model,
                let frame = object.parent, let name = object.name,
                seen.insert(ObjectIdentifier(object)).inserted
            else { return }
            // The blade and cursor nodes inherit the displacement of their cassette.
            if frame.name?.hasPrefix("Cabin_") == true || frame.name?.hasPrefix("Wiper") == true { return }
            let center = mesh.convertPosition(mesh.boundingSphere.center, to: model)
            let layout = Layout(name, center)
            // Convert directions, not positions. The object can already be rotated or scaled.
            let optic = OpticalAssembly(mesh: name)
            let dashboard = DashboardPart(mesh: name)
            let separation = dashboard?.displacement(for: name) ?? SCNVector3Zero
            parts.append(
                Part(
                    node: object, group: layout.group, corner: layout.corner,
                    optic: optic, opticalTravel: frame.convertVector(optic?.offset(name) ?? SCNVector3Zero, from: model),
                    rest: object.position,
                    offset: frame.convertVector(layout.travel, from: model),
                    rim: Configuration.Rims.allCases.first { name.hasPrefix($0.tag + "_") },
                    stretch: name.hasSuffix("_Mount") || name.hasSuffix("_Shank") ? object.scale.x : nil,
                    bolt: name.hasSuffix("_Shank"),
                    spacerScale: name.hasPrefix("Spacer_") ? object.scale.x : nil,
                    wheelCentering: frame.convertVector(layout.centering, from: model),
                    wheelTravel: frame.convertVector(layout.focused, from: model),
                    dashboard: dashboard, separation: frame.convertVector(separation, from: model),
                    opacity: object.opacity))
        }
    }

    func apply(_ state: AssemblyState, build: Configuration = Configuration()) {
        let fit = build.fitment
        guard state != previous || fitment != fit || rims != build.rims else { return }
        fitment = fit
        rims = build.rims
        let amount = CGFloat(state.fraction)
        let corner = state.solo == .wheels ? state.corner : nil
        let optic = state.solo == .optics ? state.optic : nil
        let dashboard = state.solo == .interior ? state.dashboard : nil
        let changedSelection =
            state.solo != previous.solo || optic != previous.optic || corner != previous.corner || dashboard != previous.dashboard
        let jump = abs(state.fraction - previous.fraction) > 0.14
        // A close camera moves inside the shell on the same frame as the isolation.
        // Fading the old shell there would briefly cover the target completely.
        let animate = !changedSelection && jump && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        SCNTransaction.begin()
        SCNTransaction.disableActions = !animate
        SCNTransaction.animationDuration = animate ? 0.34 : 0
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        for part in parts {
            var lateral: CGFloat = 0
            if let wheel = part.corner {
                if let rim = part.rim {
                    lateral = CGFloat(fit.shift(rim, frontAxle: wheel.front)) * (wheel.left ? 0.001 : -0.001)
                    // The wheel's bearing face must meet the spacer. Shanks reach
                    // through it and retain a constant overlap with the hub.
                    if let original = part.stretch {
                        let reach = part.bolt ? 77 : 58
                        let spacer = part.bolt ? (wheel.front ? fit.front : fit.rear) : 0
                        let length = reach - (fit.et ?? rim.et) + spacer
                        part.node.scale.x = original * CGFloat(length) / CGFloat(reach - rim.et)
                    }
                }
                if let original = part.spacerScale {
                    let mm = wheel.front ? fit.front : fit.rear
                    part.node.isHidden = mm == 0
                    part.node.scale.x = original * CGFloat(max(mm, 1)) / 10
                }
            }
            let shown =
                (state.solo == nil || state.solo == part.group)
                && (optic == nil || optic == part.optic)
                && (corner == nil || corner == part.corner)
                && (dashboard == nil || dashboard == part.dashboard
                    || (dashboard == .panel && part.dashboard != nil))
            if changedSelection { part.node.opacity = shown ? part.opacity : 0 }
            guard shown || changedSelection else { continue }
            let focus = corner != nil && shown
            var move = focus ? part.wheelCentering : SCNVector3Zero
            var offset = dashboard != nil ? part.separation : (focus ? part.wheelTravel : part.offset)
            if let optic, shown {
                move = optic.centering
                offset = part.opticalTravel
            }
            part.node.position = SCNVector3(
                part.rest.x + move.x + offset.x * amount + lateral,
                part.rest.y + move.y + offset.y * amount,
                part.rest.z + move.z + offset.z * amount
            )
        }
        SCNTransaction.commit()
        previous = state
    }
}

private struct Layout {
    let group: AssemblyGroup
    let travel: SCNVector3
    var corner: WheelCorner?
    var centering = SCNVector3Zero
    var focused = SCNVector3Zero

    init(_ name: String, _ center: SCNVector3) {
        let tokens = name.split(separator: "_")
        let tag = String(tokens.first ?? "")
        let side: Double = abs(center.x) < 0.14 ? 0 : (center.x > 0 ? 1 : -1)
        let rear = center.y > 0
        if ["Star", "Mesh", "Six", "Aristo", "Brake", "Suspension", "Spacer", "Tyre", "WheelRimBack"].contains(tag)
            || name.hasPrefix("Badge2_front_078")
        {
            group = .wheels
            let address = tokens.dropFirst().first.flatMap { WheelCorner(rawValue: String($0)) }
            let wheel = address ?? (rear ? (side > 0 ? .rl : .rr) : (side > 0 ? .fl : .fr))
            corner = wheel
            let sign = wheel.left ? 1.0 : -1.0
            let spread = Self.wheelDepth(name)
            travel = SCNVector3(sign * spread, 0, 0)
            // Centre the hub and distribute the layers around it when isolating a single corner.
            focused = SCNVector3(sign * (spread - 0.665), 0, 0)
            // The disc, spacer and barrel have different origins. Centre the hub once.
            centering = SCNVector3(-sign * (wheel.front ? 0.7565 : 0.747), wheel.front ? 1.2135 : -1.2975, 0.389)
        } else if tag == "Cabin" || tag == "Cube" {
            group = .interior
            travel = Self.cabinTravel(tokens.dropFirst().first ?? "")
        } else if tag.hasPrefix("Optic") || tag.hasPrefix("Headlight")
            || tag.hasPrefix("TailLight") || name.hasPrefix("FrontWing_011_Glass")
        {
            group = .optics
            let back = tag.hasPrefix("OpticBack") || tag.hasPrefix("TailLight") || tag == "OpticCentre"
            let outward = tag.hasSuffix("L") ? 1.0 : (tag.hasSuffix("R") ? -1.0 : side)
            let lens = name.contains("Cover")
            if name.contains("Repeater") || name.contains("SideCover") {
                travel = SCNVector3(outward * (lens ? 0.68 : 0.51), 0, 0.38)
            } else {
                let depth: Double
                if name.contains("_Bulb") {
                    depth = 0.55
                } else if name.contains("Prism") {
                    depth = 0.74
                } else if lens {
                    depth = 0.83
                } else if name.contains("Housing") || name.contains("Taillight") {
                    depth = 0.44
                } else {
                    depth = 0.64
                }
                travel = SCNVector3(outward * 0.34, back ? depth : -depth, 0.35)
            }
        } else if tag.hasPrefix("Windscreen") || tag.hasPrefix("Wiper") || name.contains("Window")
            || name.contains("_Divider")
        {
            group = .glass
            if tag.hasPrefix("Wind") || tag.hasPrefix("Wiper") {
                travel = SCNVector3(0, rear ? 0.49 : -0.49, 0.81)
            } else {
                travel = SCNVector3(side * 0.88, 0, 0.65)
            }
        } else if name.contains("Door") || name.contains("_Card") || name.contains("_Handle") || name.contains("_Shut")
            || name.contains("_Trim") && ["Three", "Five"].contains(tag)
            || tag == "Strip" || tag == "WingMirror" || name.hasPrefix("Five_Panel")
        {
            group = .doors
            // Some panels span both sides in a single mesh. Lift those as a pair.
            if side == 0 {
                travel = SCNVector3(0, 0, 0.52)
            } else {
                travel = SCNVector3(side * (tag == "WingMirror" ? 1.02 : 0.72), 0, 0.14)
            }
        } else if tag == "BumperBack" || name.hasPrefix("Sport_BumperBack") || tag.hasPrefix("Tailgate")
            || tag == "Wing" || tag == "Tail"
            || name.hasPrefix("Badge_back") || name.contains("Exhaust")
            || (rear && ["Street", "Plate", "LicenseFront"].contains(tag))
        {
            group = .rear
            if tag == "Wing" {
                travel = SCNVector3(0, 0.88, 0.81)
            } else if tag.hasPrefix("Tailgate") || name.hasPrefix("Badge_back") {
                travel = SCNVector3(0, 0.90, 0.24)
            } else {
                travel = SCNVector3(0, 0.84, 0)
            }
        } else if [
            "Bonnet", "FrontWing", "Grill", "GrillBack", "BumperFront", "Plate", "Street", "Sport",
            "LicenseFront", "Badge2",
        ].contains(tag) {
            group = .front
            if tag == "Bonnet" {
                travel = SCNVector3(0, -0.45, 0.74)
            } else if tag == "FrontWing" {
                travel = SCNVector3(side * 0.56, -0.27, 0.23)
            } else {
                travel = SCNVector3(0, -0.86, 0)
            }
        } else {
            group = .shell
            if tag.hasPrefix("Aerial") || tag == "Rack" {
                travel = SCNVector3(0, 0, 1.03)
            } else if tag == "Underbody" {
                travel = SCNVector3Zero
            } else {
                travel = SCNVector3(0, 0, 0.30)
            }
        }
    }

    private static func cabinTravel(_ part: Substring) -> SCNVector3 {
        if part.hasPrefix("SeatLeft") || part.hasPrefix("SeatRight") {
            return SCNVector3(part.hasPrefix("SeatLeft") ? 0.21 : -0.21, 0.10, 1.08)
        } else if part.hasPrefix("Rear") || part.hasPrefix("Parcel") {
            return SCNVector3(0, 0.42, 0.93)
        } else if part.hasPrefix("Door") {
            return SCNVector3(part.hasPrefix("DoorLeft") ? 0.51 : -0.51, 0, 0.42)
        } else if ["Wheel", "Column", "Stalk"].contains(where: { part.hasPrefix($0) }) {
            return SCNVector3(0, 0.05, 1.17)
        } else if ["Headliner", "Map", "Visor", "Grab", "Mirror"].contains(where: { part.hasPrefix($0) }) {
            return SCNVector3(0, 0, 1.27)
        } else if ["CentreTunnel", "Armrest", "Parking", "Shift", "Floor"].contains(where: {
            part.hasPrefix($0)
        }) {
            return SCNVector3(0, 0, 0.62)
        } else {
            return SCNVector3(0, -0.41, 0.97)
        }
    }

    private static func wheelDepth(_ name: String) -> Double {
        if name.hasPrefix("Suspension_") { return 0.02 }
        if name.hasPrefix("Spacer_") { return 0.34 }
        if name.contains("_Disc") || name.contains("_Hat") || name.contains("Brake") { return 0.18 }
        if name.contains("_Tyre") || name.contains("_Shoulder") || name.contains("Tread") { return 0.43 }
        if name.contains("_Bolt") || name.contains("_Shank") { return 1.01 }
        if name.contains("_Roundel") || name.contains("_Cap") || name.contains("_Lip") { return 1.15 }
        return 0.78
    }
}
