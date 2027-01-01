import AppKit
import MetalKit
import SceneKit

/// Tileable relief made by Art/material_maps.py: slope in red and green, height in blue.
@MainActor enum Grain: String {
    case sand = "Sand"
    case pebble = "Pebble"
    case hide = "Hide"
    case twill = "Twill"
    case pile = "Pile"

    private static var loaded = [Grain: MTLTexture]()

    var map: MTLTexture? {
        if let map = Self.loaded[self] { return map }
        guard let url = Bundle.module.url(forResource: "Material" + rawValue, withExtension: "png"),
            let device = MTLCreateSystemDefaultDevice(),
            let map = try? MTKTextureLoader(device: device).newTexture(URL: url, options: [.SRGB: false, .generateMipmaps: true])
        else { return nil }
        Self.loaded[self] = map
        return map
    }
}

/// What a named material of the Blender file becomes in the application.
@MainActor struct Recipe {
    var color: NSColor?
    var rough: Double
    var metal = 0.0
    var coat = 0.0
    var grain: Grain?
    /// Size of one tile in metres, relief, contrast of the hollows, fuzz.
    var tile = 0.04
    var relief = 0.5
    var shade = 0.4
    var fuzz = 0.0
    var brushed: Bool?
    var tyre = false
    /// Colour of the woven figure.
    var thread: NSColor?

    func apply(to m: SCNMaterial) {
        m.lightingModel = .physicallyBased
        if let color { m.diffuse.contents = color }
        m.roughness.contents = rough
        m.metalness.contents = metal
        if coat > 0 {
            m.clearCoat.contents = coat
            m.clearCoatRoughness.contents = 0.06
        }
        if let grain, let map = grain.map {
            m.shaderModifiers = [.surface: thread == nil ? MaterialShaders.grain : MaterialShaders.jacquard]
            m.diffuse.contents = map
            m.diffuse.mipFilter = .linear
            m.setValue(NSValue(scnVector4: (color ?? .gray).linear(1)), forKey: "tone")
            if let thread { m.setValue(NSValue(scnVector4: thread.linear(1)), forKey: "yarn") }
            m.setValue(NSValue(scnVector4: .init(1 / tile, relief, shade, fuzz)), forKey: "grain")
        } else if let brushed {
            m.shaderModifiers = [.surface: MaterialShaders.brushed]
            m.setValue(Float(brushed ? 1 : 0), forKey: "turned")
        } else if tyre {
            m.shaderModifiers = [.surface: MaterialShaders.tyre]
        }
    }

    static func plastic(_ white: Double, _ rough: Double = 0.62, relief: Double = 0.75) -> Recipe {
        Recipe(color: gray(white), rough: rough, grain: .sand, tile: 0.062, relief: relief, shade: 0.5)
    }
    static func rubber(_ white: Double, _ rough: Double = 0.82) -> Recipe {
        Recipe(color: gray(white), rough: rough, grain: .sand, tile: 0.045, relief: 0.35, shade: 0.35)
    }
    static func foam(_ white: Double, _ rough: Double = 0.66, tile: Double = 0.050) -> Recipe {
        Recipe(color: gray(white), rough: rough, grain: .pebble, tile: tile, relief: 0.6, shade: 0.6)
    }
    static func leather(_ white: Double, _ rough: Double = 0.48) -> Recipe {
        Recipe(color: gray(white), rough: rough, grain: .hide, tile: 0.085, relief: 0.75, shade: 0.8)
    }
    static func cloth(_ white: Double, tile: Double = 0.10) -> Recipe {
        Recipe(color: gray(white), rough: 0.93, grain: .twill, tile: tile, relief: 1.3, shade: 2.4, fuzz: 1.6)
    }
    static func pile(_ white: Double, tile: Double = 0.14, relief: Double = 1.8) -> Recipe {
        Recipe(color: gray(white), rough: 1, grain: .pile, tile: tile, relief: relief, shade: 2.6, fuzz: 1.2)
    }
    static func metal(_ r: Double, _ g: Double, _ b: Double, _ rough: Double) -> Recipe {
        Recipe(color: NSColor(srgbRed: r, green: g, blue: b, alpha: 1), rough: rough, metal: 1)
    }
    static func gloss(_ white: Double, coat: Double = 1) -> Recipe {
        Recipe(color: gray(white), rough: 0.3, coat: coat)
    }
    /// Very slightly blue, as black polymers are.
    static func gray(_ white: Double) -> NSColor {
        NSColor(srgbRed: white * 0.985, green: white, blue: white * 1.02, alpha: 1)
    }

    /// Blender appends _001 to duplicates.
    static func named(_ name: String) -> Recipe? {
        if let exact = book[name] { return exact }
        guard let cut = name.lastIndex(of: "_"), Int(name[name.index(after: cut)...]) != nil else { return nil }
        return book[String(name[..<cut])]
    }

    private static let book: [String: Recipe] = [
        // Body
        "Trim": .plastic(0.115), "Louvre": .plastic(0.105), "Black": .plastic(0.05), "Tailgate_Satin": .plastic(0.10),
        "Tailgate_Undercut": .plastic(0.04, 0.8), "WingMirror_SatinBlack": .plastic(0.115), "BladePolymer": .plastic(0.09, 0.5),
        "AerialABS": .plastic(0.10, 0.55), "AerialJacket": .rubber(0.09, 0.62), "PillarLining": .plastic(0.15, 0.72),
        "GlassRunSatin": .rubber(0.08, 0.6), "ApertureEPDM": .rubber(0.075), "OpticRubber": .rubber(0.07), "AerialEPDM": .rubber(0.07),
        "WipingEdge": .rubber(0.05), "Rubber": .rubber(0.06), "Flocked": .pile(0.06, tile: 0.02, relief: 0.4),
        "BlackGloss": .gloss(0.03), "WindowEnamel": .gloss(0.02, coat: 0.6), "Plate": .init(color: gray(0.90), rough: 0.42, coat: 0.5),
        "BladeSteel": .plastic(0.09, 0.42, relief: 0.1),
        // Bright parts
        "Chrome": .metal(0.86, 0.87, 0.88, 0.06), "BrightEdge": .metal(0.90, 0.91, 0.92, 0.26),
        "OpticBezel": .metal(0.88, 0.89, 0.91, 0.10), "OpticSilver": .metal(0.95, 0.955, 0.96, 0.05), "OpticShield": .metal(0.80, 0.81, 0.82, 0.10),
        "OpticMetal": .metal(0.60, 0.59, 0.56, 0.3), "WingMirror_BlueGlass": .metal(0.74, 0.82, 0.90, 0.01), "Cabin_MirrorGlass": .metal(0.84, 0.86, 0.86, 0.01),
        // Wheels
        "TyreSurface": .init(color: gray(0.135), rough: 0.8, tyre: true), "SidewallLettering": .init(color: gray(0.20), rough: 0.6),
        "TurnedRotor": .init(color: NSColor(srgbRed: 0.66, green: 0.655, blue: 0.64, alpha: 1), rough: 0.34, metal: 0.7, brushed: true),
        "BrakeCaliber": .init(color: gray(0.44), rough: 0.55, metal: 0.7, grain: .sand, tile: 0.06, relief: 0.6, shade: 0.5),
        "HubSteel": .init(color: gray(0.50), rough: 0.38, metal: 0.9, grain: .sand, tile: 0.05, relief: 0.25, shade: 0.4),
        "LugRecess": .plastic(0.07, 0.5), "SuspensionEnamel": .init(color: gray(0.10), rough: 0.4, coat: 0.3),
        // Dashboard and doors
        "Dash_FinePebble": .foam(0.175), "Dash_KneeTrim": .foam(0.155), "Cabin_SoftTouch": .foam(0.16), "Cabin_DoorPVC": .foam(0.165),
        "Dash_Graphite": .plastic(0.13), "Dash_Vane": .plastic(0.125, 0.55), "HVAC_Anthracite": .plastic(0.13), "HVAC_SoftTouch": .plastic(0.155, 0.7),
        "SwitchGraphite": .plastic(0.12, 0.6), "HVAC_Rubber": .rubber(0.10, 0.7), "OEM_Black": .plastic(0.09, 0.5), "OEM_Satin": .plastic(0.15, 0.48),
        "Cabin_ABS": .plastic(0.075, 0.6), "Cabin_TunnelPVC": .plastic(0.15, 0.6, relief: 0.6), "Cabin_DoorSwitch": .plastic(0.105, 0.5),
        "Cabin_DoorWell": .plastic(0.05, 0.75), "Cabin_Shifter_Plastic": .plastic(0.13), "Stalk_GrainedBlack": .plastic(0.115, 0.55),
        "Stalk_SatinBlack": .plastic(0.13, 0.42), "Stalk_RubberBlack": .rubber(0.07), "Mirror_Shadow": .plastic(0.10),
        "Cabin_Shifter_GlossBlack": .gloss(0.03), "HVAC_Satin": .metal(0.60, 0.61, 0.63, 0.32), "Dash_Key": .metal(0.62, 0.63, 0.65, 0.28),
        "Cabin_PedalRest_Polymer": .plastic(0.10), "Cabin_PedalRubber": .rubber(0.07),
        "Cabin_FootBrushed": .init(color: NSColor(srgbRed: 0.77, green: 0.775, blue: 0.78, alpha: 1), rough: 0.30, metal: 1, brushed: false),
        "Cabin_WheelBrushed": .init(color: NSColor(srgbRed: 0.74, green: 0.75, blue: 0.76, alpha: 1), rough: 0.28, metal: 1, brushed: false),
        // Sewn and woven
        "Cabin_WheelNappa": .leather(0.105, 0.46), "Cabin_Leather": .leather(0.11), "Cabin_Shifter_BootLeather": .leather(0.105, 0.55),
        "Cabin_DoorArmPad": .leather(0.13, 0.52), "Cabin_WheelAirbagSkin": .foam(0.13, 0.6, tile: 0.052),
        "Cabin_Anthracite": .cloth(0.155), "Cabin_DoorCloth": .cloth(0.19), "Cabin_SeatWelt": .cloth(0.10, tile: 0.045),
        "Cabin_Carpet": .pile(0.12), "Cabin_Binding": .cloth(0.13, tile: 0.045),
        "Cabin_Headlining": .init(color: NSColor(srgbRed: 0.70, green: 0.69, blue: 0.665, alpha: 1), rough: 1, grain: .pile, tile: 0.05, relief: 0.8, shade: 0.5),
    ]
}

extension NSColor {
    /// Shader arguments are in linear light.
    func linear(_ w: Double) -> SCNVector4 {
        let c = usingColorSpace(.linearSRGB) ?? self
        return SCNVector4(c.redComponent, c.greenComponent, c.blueComponent, w)
    }
}

extension NSColorSpace {
    fileprivate static let linearSRGB = NSColorSpace(cgColorSpace: CGColorSpace(name: CGColorSpace.linearSRGB)!)!
}
