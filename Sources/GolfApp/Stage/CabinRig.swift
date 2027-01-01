import AppKit
import GolfCore
import SceneKit

struct SeatDials: Equatable {
    var driver = 0
    var passenger = 0
}

/// Bind only named Blender parts. Never create a second cockpit on entering the vehicle.
@MainActor final class CabinRig {
    private var variants = [String: [SCNNode]]()
    private var outlets = VentRig()
    private var controls = DriverControls()
    private var lastDials = SeatDials()
    private var lastControlState: Twin?
    private var driverDial: SCNNode?
    private var passengerDial: SCNNode?
    private var inlays = Set<SCNMaterial>()
    private var fabric = Set<SCNMaterial>()
    private var dressed = Set<SCNMaterial>()
    private var lampFace: SCNMaterial?
    private let dome = SCNLight()
    private var last: Configuration?
    private var inside: Bool?
    private var seatBacks = [SCNNode]()
    private var illumination = Set<SCNMaterial>()
    private var ignition: Bool?

    init(model: SCNNode) {
        model.enumerateChildNodes { [self] mesh, _ in
            // The underbody rises a few millimetres through the front mats.
            if let under = mesh.parent, under.name?.hasPrefix("Underbody_006") == true, mesh.geometry != nil {
                mesh.simdPosition += under.simdConvertVector([0, 0, -0.02], from: model)
            }
            guard let obj = mesh.parent, let name = obj.name, name.hasPrefix("Cabin_"),
                let geometry = mesh.geometry
            else { return }
            let part = String(name.dropFirst(6))
            controls.register(obj, name: part)
            // The column shares black ABS with the deep recesses. Keep the satin
            // highlights on the circular sleeve visible behind the steering wheel.
            if part == "Column", let sleeve = geometry.firstMaterial?.copy() as? SCNMaterial {
                sleeve.name = "ColumnSleeve"
                Recipe(color: Recipe.gray(0.10), rough: 0.7).apply(to: sleeve)
                geometry.firstMaterial = sleeve
            }
            if part == "SeatHeat_LeftWheel" { driverDial = obj }
            if part == "SeatHeat_RightWheel" { passengerDial = obj }
            // Separate the 28 µm silk-screen from the lens at SceneKit depth precision.
            if part.hasPrefix("HazardPrint") { mesh.position.y += 0.00045 }
            outlets.register(obj, name: part)
            for key in [
                "Radio_", "Gamma_", "Manual_", "Climatronic_", "Armrest",
                "SeatHeat_", "SwitchBlank",
            ] where part.hasPrefix(key) {
                variants[key, default: []].append(mesh)
                break
            }
            if (part.hasPrefix("SeatLeft") || part.hasPrefix("SeatRight"))
                && !["Cushion", "Thigh", "Frame", "Rail", "Buckle", "Release"].contains(where: part.contains)
            {
                seatBacks.append(mesh)
            }
            for m in geometry.materials {
                guard let id = m.name else { continue }
                m.isDoubleSided = true
                // The instrument cluster has its own materials.
                if !part.hasPrefix("Cluster"), dressed.insert(m).inserted {
                    if id.hasPrefix("Dash_Shadow") || id.hasPrefix("HVAC_Recess") {
                        m.lightingModel = .lambert
                        m.diffuse.contents = NSColor(white: 0.023, alpha: 1)
                    } else {
                        Recipe.named(id)?.apply(to: m)
                    }
                }
                if id.hasPrefix("Cabin_Jacquard") { fabric.insert(m) }
                if id == "Cabin_DoorWood" { inlays.insert(m) }
                if part == "MapLens" { lampFace = m }
                if id == "Cabin_Sony_Glass" || id == "Cabin_ClusterLens" {
                    Self.glazing(m, alpha: 0.045)
                } else if id.hasPrefix("Cabin_Sony_UI") {
                    let color: NSColor =
                        switch id {
                        case "Cabin_Sony_UI_White": .white
                        case "Cabin_Sony_UI_Dim": .init(srgbRed: 0.61, green: 0.73, blue: 0.84, alpha: 1)
                        case "Cabin_Sony_UI_Tile": .init(srgbRed: 0.17, green: 0.24, blue: 0.32, alpha: 1)
                        case "Cabin_Sony_UI_Accent": .init(srgbRed: 1, green: 0.47, blue: 0.05, alpha: 1)
                        default: .init(srgbRed: 0.09, green: 0.15, blue: 0.22, alpha: 1)
                        }
                    m.lightingModel = .constant
                    m.diffuse.contents = NSColor.black
                    m.emission.contents = color
                    illumination.insert(m)
                } else if id == "Cabin_ClusterLCDGhost" || id == "Cabin_ClusterNeedle" {
                    illumination.insert(m)
                    m.emission.contents = m.diffuse.contents
                }
            }
        }
        dome.type = .omni
        dome.color = NSColor(srgbRed: 1, green: 0.96, blue: 0.92, alpha: 1)
        dome.attenuationStartDistance = 0.16
        dome.attenuationEndDistance = 1.44
        let mount = SCNNode()
        mount.position = .init(0, 0.07, 1.24)
        mount.light = dome
        model.addChildNode(mount)
    }

    static func glazing(_ mat: SCNMaterial, alpha: CGFloat) {
        mat.lightingModel = .physicallyBased
        mat.transparencyMode = .singleLayer
        mat.writesToDepthBuffer = false
        // The panes are closed volumes, `glass` accounts for both faces.
        mat.isDoubleSided = false
        mat.transparency = alpha
        // The faint green of soda-lime glass.
        mat.diffuse.contents = NSColor(srgbRed: 0.045, green: 0.075, blue: 0.07, alpha: 1)
        mat.roughness.contents = 0.02
        mat.metalness.contents = 0
        mat.shaderModifiers = [.surface: MaterialShaders.pane, .fragment: MaterialShaders.glass]
    }

    private func configure(_ c: Configuration) {
        let gamma = !c.options.contains("Sony XAV-AX3005DB")
        let climate = c.options.contains("Climatronic")
        let heatedSeats = c.options.contains("Sièges chauffants")
        let visible = [
            "Radio_": !gamma, "Gamma_": gamma, "Manual_": !climate, "Climatronic_": climate,
            "Armrest": c.options.contains("Accoudoir central"),
            "SeatHeat_": heatedSeats, "SwitchBlank": !heatedSeats,
        ]
        for (key, nodes) in variants {
            for node in nodes { node.isHidden = visible[key] != true }
        }
        if last == nil || last?.decor != c.decor {
            let trim = c.decor ?? 0
            for m in inlays {
                m.diffuse.contents = trim == 1 ? Self.brushed : trim == 2 ? NSColor(white: 0.16, alpha: 1) : Self.walnut
                m.diffuse.wrapS = .repeat
                m.diffuse.wrapT = .repeat
                m.roughness.contents = trim == 0 ? 0.45 : trim == 1 ? 0.32 : 0.62
                m.metalness.contents = trim == 1 ? 1.0 : 0.0
                m.clearCoat.contents = trim == 0 ? 1.0 : 0.0
                m.clearCoatRoughness.contents = 0.04
                m.diffuse.mipFilter = .linear
            }
        }
        if last?.textile != c.textile {
            let code = String(c.textile.prefix(2))
            let leather = code.hasPrefix("V")
            let base: Int =
                switch code {
                case "AM", "CZ", "RG", "VH", "VW": 0xC2AA8A
                case "AJ", "CR", "RF", "VE", "VR": 0x7E8085
                case "RE": 0x8E2027
                case "RJ", "À ": 0x24448D
                default: 0x32353B
                }
            let color = NSColor(rgb: base)
            var recipe = leather ? Recipe.leather(0.1) : Recipe.cloth(0.13)
            if leather { recipe.color = color } else { recipe.thread = color }
            for m in fabric { recipe.apply(to: m) }
        }
        last = c
    }

    func apply(
        _ config: Configuration, _ t: Twin, dials: SeatDials = .init()
    ) {
        guard lastControlState != t || last != config || lastDials != dials else { return }
        lastDials = dials
        outlets.apply(t.airflow)
        controls.apply(t, from: lastControlState)
        lastControlState = t
        if last != config { configure(config) }
        // The printed digits are children of their drum, one sixth of a turn apart.
        let step = config.options.contains("Sièges chauffants") ? Double.pi / 3 : 0
        driverDial?.eulerAngles.x = Double(dials.driver) * step
        passengerDial?.eulerAngles.x = Double(dials.passenger) * step
        if inside != t.inside {
            for node in seatBacks { node.isHidden = t.inside }
            inside = t.inside
        }
        if ignition != t.ignition {
            for material in illumination { material.emission.intensity = t.ignition ? 0.72 : 0 }
            ignition = t.ignition
        }
        dome.intensity = t.cabin ? 92 : (t.inside && !t.night ? 6 : 0)
        lampFace?.emission.contents = t.cabin ? NSColor.orange : NSColor.black
    }
}
