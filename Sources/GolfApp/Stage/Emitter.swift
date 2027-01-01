import AppKit
import GolfCore
import SceneKit

/// USDZ may share the same base material across both sides. Only duplicate the emissive slot.
@MainActor struct Emitter {
    private let emission: SCNMaterialProperty
    private let level: CGFloat

    init(_ geometry: SCNGeometry, _ color: NSColor, level: CGFloat = 1.65) {
        let material = geometry.firstMaterial?.copy() as? SCNMaterial ?? SCNMaterial()
        material.isDoubleSided = material.name?.hasPrefix("OpticPrism") != true
        material.emission.contents = color
        material.emission.intensity = 0
        geometry.firstMaterial = material
        emission = material.emission
        self.level = level
    }

    static func diffuser(_ name: String) -> String? {
        let parts = name.split(separator: "_")
        guard parts.count == 2 else { return nil }
        let socket: String
        switch parts[1] {
        case "StopPrismCover": socket = "Brake"
        case "IndicatorPrismCover": socket = "RearIndicator"
        case "RunningPrismCover": socket = "Tail"
        case "LowPrismCover": socket = "RearFog"
        case "ReversePrismCover": socket = "Reverse"
        case "FrontIndicatorPrismCover": socket = "FrontIndicator"
        case "FogPrismCover": socket = "Fog"
        case "RepeaterPrismCover": socket = "Repeater"
        default: return nil
        }
        return String(parts[0]) + "_" + socket
    }

    init(_ geometry: SCNGeometry, lamp: Lamp, bulb: Bool, prism: Bool = false) {
        let color: NSColor
        let power: CGFloat
        switch lamp.function {
        case .frontIndicator, .rearIndicator, .repeater:
            color = NSColor(srgbRed: 1, green: 0.51, blue: 0.015, alpha: 1)
            power = 2.2
        case .brake, .tail, .rearFog:
            color = NSColor(srgbRed: 1, green: 0.023, blue: 0.012, alpha: 1)
            power = lamp.function == .tail ? 0.61 : 3.2
        case .position, .dipped, .main, .fog, .reverse:
            color = NSColor(srgbRed: 1, green: 0.935, blue: 0.805, alpha: 1)
            switch lamp.function {
            case .main: power = 3.5
            case .position: power = 0.83
            default: power = 2.2
            }
        }
        let attenuation: CGFloat = prism ? 0.27 : (lamp.side == .centre ? 0.23 : 1)
        self.init(geometry, color, level: bulb ? power * 4.2 : power * attenuation)
        guard !bulb, lamp.side != .centre, lamp.function != .repeater,
            let mat = geometry.firstMaterial
        else { return }
        let (lo, hi) = geometry.boundingBox
        guard hi.x > lo.x, hi.z > lo.z else { return }
        var box = SCNVector4((lo.x + hi.x) / 2, (lo.z + hi.z) / 2, 2 / (hi.x - lo.x), 2 / (hi.z - lo.z))
        if prism && !lamp.function.front && lamp.function != .reverse {
            let shift: CGFloat = lamp.function == .rearFog ? 0.49 : 0.27
            box.x -= (lamp.side == .left ? shift : -shift) / box.z
            box.z *= 1.5
        }
        mat.shaderModifiers = [
            .surface: prism ? Self.prism : Self.reflector, .fragment: prism ? MaterialShaders.glass : "",
        ].filter { !$0.value.isEmpty }
        mat.setValue(NSValue(scnVector4: box), forKey: "lampBounds")
    }

    func apply(_ state: Lamp.State, epoch: CFTimeInterval) {
        emission.removeAnimation(forKey: "indicator")
        emission.intensity = state == .steady ? level : 0
        guard state == .flashing else { return }
        let pulse = CAKeyframeAnimation(keyPath: "intensity")
        pulse.values = [0, level, level, 0, 0]
        pulse.keyTimes = [0, 0.06, 0.49, 0.57, 1]
        pulse.duration = 0.70
        pulse.beginTime = epoch
        pulse.repeatCount = .infinity
        emission.addAnimation(pulse, forKey: "indicator")
    }

    /// Lenses reflect the room at full strength whatever their colour.
    /// The prisms are dull: their facets are finer than a pixel and would sparkle.
    static func glaze(_ node: SCNNode) {
        node.renderingOrder = 4
        for mat in node.geometry?.materials ?? [] {
            let veil: CGFloat, color: Int, rough: Double
            switch mat.name {
            case "OpticClear": (veil, color, rough) = (0.05, 0xB8C4CC, 0.01)
            case "OpticRuby": (veil, color, rough) = (0.36, 0x86000A, 0.03)
            case "OpticSmoke": (veil, color, rough) = (0.40, 0x1C1614, 0.03)
            case "OpticPrismRuby": (veil, color, rough) = (0.52, 0x9A000A, 0.34)
            case "OpticPrismSmoke": (veil, color, rough) = (0.52, 0x2C1F1D, 0.34)
            case "OpticPrismClear": (veil, color, rough) = (0.26, 0x8E979C, 0.34)
            case "OpticPrismAmber": (veil, color, rough) = (0.62, 0xFF7A08, 0.34)
            case "OpticBulbGlass": (veil, color, rough) = (0.14, 0x9AA4AA, 0.03)
            default: continue
            }
            if let name = node.parent?.name {
                if name.hasSuffix("CapsulesCover") || name.hasSuffix("AmberCover") { node.renderingOrder = 2 }
                if name.hasSuffix("PrismCover") { node.renderingOrder = 3 }
            }
            mat.lightingModel = .physicallyBased
            mat.transparencyMode = .singleLayer
            mat.transparency = veil
            mat.transparent.contents = NSColor.white
            mat.diffuse.contents = NSColor(rgb: color)
            mat.emission.contents = NSColor.black
            mat.roughness.contents = rough
            mat.metalness.contents = 0
            mat.shaderModifiers = [.surface: MaterialShaders.pane, .fragment: MaterialShaders.glass]
            mat.writesToDepthBuffer = false
            mat.isDoubleSided = false
        }
    }

    private static let reflector = MaterialShaders.alone + """

        #pragma arguments
        float4 lampBounds;
        #pragma body
        float3 p = (scn_node.inverseModelViewTransform * float4(_surface.position, 1.0)).xyz;
        float2 uv = (p.xz - lampBounds.xy) * lampBounds.zw;
        // The bowl is pressed in flutes, each catches the bulb on one edge.
        float flute = fract(atan2(uv.y, uv.x) * 5.73);
        float facets = 0.7 + 0.9 * smoothstep(0.0, 0.8, flute) * smoothstep(1.0, 0.9, flute) + 0.4 * abs(_surface.normal.y);
        _surface.emission.rgb *= 0.012 + facets * exp(-3.8 * dot(uv, uv));
        """

    private static let prism = reflector + "\n" + MaterialShaders.pane
}
