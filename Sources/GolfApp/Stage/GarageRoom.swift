import AppKit
import SceneKit

/// Walls, furniture and lamps of the workshop. One mesh per side, lit by baked pictures. The furniture has its colours in another one,
/// the walls stand in limewashed brick drawn here so that it stays sharp from close up.
/// The camera turns outside the walls: each side steps aside before it can come between the lens and the car.
@MainActor final class GarageRoom {
    let node = SCNNode()
    private(set) var surfaces = [SCNMaterial]()
    private var lamps = [SCNMaterial]()

    init() {
        guard let url = GarageShade.file("Garage", "scn"), let set = try? SCNScene(url: url) else { return }
        node.name = "Garage"
        var baked = [String: SCNMaterial]()
        set.rootNode.enumerateChildNodes { child, _ in
            guard let geometry = child.geometry, let name = [child.name, child.parent?.name].compactMap({ $0 }).first(where: { $0.contains("_") || $0 == "Ceiling" || $0 == "Panes" })
            else { return }
            let atlas = name.hasPrefix("Walls") ? "Walls" : name.hasPrefix("Props") ? "Props" : name.hasPrefix("Tubes") ? "Tubes" : name.hasPrefix("Panes") ? "Panes" : "Ceiling"
            // One material per side, so that each knows the direction in which it steps aside.
            let side = String(name.split(separator: "_").dropFirst().first ?? "")
            let key = atlas + side
            let material = baked[key] ?? make(atlas, side)
            baked[key] = material
            geometry.materials = [material]
            let part = SCNNode(geometry: geometry)
            part.name = "Garage_" + key
            part.simdTransform = child.simdWorldTransform
            part.castsShadow = false
            part.categoryBitMask = Fusion.Layer.room
            node.addChildNode(part)
        }
        node.eulerAngles.x = -.pi / 2
        for hole in Self.openings { addShafts(hole) }
    }

    /// Late sun, or a little moon, in the dust behind the windows: one sheet for each column of panes.
    private static let openings: [(from: Float, to: Float, low: Float, high: Float, columns: Int)] = [(-4.75, -2.15, 1.32, 2.78, 4), (-1.5, 1.5, 1.51, 2.0, 4), (2.15, 4.75, 1.32, 2.78, 4)]
    private func addShafts(_ hole: (from: Float, to: Float, low: Float, high: Float, columns: Int)) {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.blendMode = .add
        material.writesToDepthBuffer = false
        material.isDoubleSided = true
        material.shaderModifiers = [.surface: Self.dust]
        var points = [SCNVector3](), places = [CGPoint](), corners = [Int32]()
        let step = (hole.to - hole.from) / Float(hole.columns), run = SIMD3<Float>(-0.60, -0.46, 1) * 4.6
        for column in 0..<hole.columns {
            let foot = Int32(points.count), x = hole.from + (Float(column) + 0.5) * step
            for (y, v) in [(hole.low, 0.0), (hole.high, 1.0)] {
                let start = SIMD3<Float>(x, y, -7)
                points += [SCNVector3(start), SCNVector3(start + run)]
                places += [CGPoint(x: 0, y: v), CGPoint(x: 1, y: v)]
            }
            corners += [0, 1, 3, 0, 3, 2].map { $0 + foot }
        }
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: points), SCNGeometrySource(textureCoordinates: places)], elements: [SCNGeometryElement(indices: corners, primitiveType: .triangles)])
        geometry.materials = [material]
        let sheet = SCNNode(geometry: geometry)
        sheet.name = "Garage_Shafts"
        sheet.castsShadow = false
        sheet.renderingOrder = 15
        // Out of the mirror of the floor.
        sheet.categoryBitMask = Fusion.Layer.light
        sheet.eulerAngles.x = .pi / 2  // the room itself is laid down
        lamps.append(material)
        node.addChildNode(sheet)
    }

    private func make(_ atlas: String, _ side: String) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.name = "Garage"
        // The furniture leaves before its wall: the lens never crosses a bench.
        let wall = atlas == "Walls"
        let leave = switch String(side.suffix(2)) {
        case "NX", "on": SCNVector4(-1, 0, 0, wall ? 5.1 : 4.4)
        case "PX": SCNVector4(1, 0, 0, wall ? 5.1 : 4.4)
        case "NZ": SCNVector4(0, 0, -1, wall ? 6.7 : 4.5)
        case "PZ": SCNVector4(0, 0, 1, wall ? 6.7 : 4.6)
        default: atlas == "Panes" ? SCNVector4(0, 0, -1, 6.7) : SCNVector4(0, 1, 0, 2.7)
        }
        material.setValue(NSValue(scnVector4: leave), forKey: "leave")
        if atlas == "Tubes" || atlas == "Panes" {
            material.shaderModifiers = [.geometry: Self.stepAside, .surface: atlas == "Tubes" ? Self.tube : GarageShade.arguments + GarageShade.lampLight + Self.panes]
            if atlas == "Tubes" {
                // Neutral white over the car by day, tungsten and a red tube by night.
                let (day, night) = switch side {
                case "Neon": (SCNVector3(1.25, 0.42, 0.24), SCNVector3(3.4, 0.62, 0.22))
                case "Lines": (SCNVector3(1.7, 1.66, 1.58), SCNVector3(1.5, 1.16, 0.80))
                case "Bulbs": (SCNVector3(1.05, 0.86, 0.60), SCNVector3(2.6, 1.50, 0.62))
                default: (SCNVector3(1.5, 1.28, 0.92), SCNVector3(2.8, 1.75, 0.80))
                }
                material.setValue(NSValue(scnVector3: day), forKey: "dayTint")
                material.setValue(NSValue(scnVector3: night), forKey: "nightTint")
                lamps.append(material)
            } else {
                surfaces.append(material)
            }
            return material
        }
        // Fine colours of the furniture on their own: their light is soft, a picture sixteen times smaller holds it.
        let pictures = atlas == "Props" ? [(material.diffuse, "GaragePropsColor")] : [(material.diffuse, "Garage" + atlas + "Day"), (material.emission, "Garage" + atlas + "Night")]
        for (slot, name) in pictures {
            slot.contents = GarageShade.texture(name)
            slot.mipFilter = .linear
            slot.maxAnisotropy = 8
        }
        let extra = switch atlas {
        case "Walls": [("brick", "GarageBrick"), ("concrete", "GarageConcrete")]
        case "Props": [("dayLight", "GaragePropsDay"), ("nightLight", "GaragePropsNight"), ("daySheen", "GarageSheenDay"), ("nightSheen", "GarageSheenNight")]
        default: [(String, String)]()
        }
        for (key, name) in extra { material.setValue(SCNMaterialProperty(contents: GarageShade.texture(name) as Any), forKey: key) }
        material.shaderModifiers = [.geometry: Self.stepAside, .surface: GarageShade.arguments + (wall ? Self.bricks : atlas == "Props" ? Self.furniture : GarageShade.lampLight + Self.beams)]
        surfaces.append(material)
        return material
    }

    func apply(night: Bool) {
        for material in surfaces + lamps { material.setValue(night ? Float(0) : Float(1), forKey: "daylight") }
    }

    /// Seen from outside, a side folds to nothing in the vertex stage. It is behind the lens at that moment.
    /// The mirrored camera of the floor counts as the real one.
    private static let stepAside = """
        #pragma arguments
        float4 leave;
        #pragma body
        float3 lens = scn_frame.inverseViewTransform[3].xyz;
        lens.y = abs(lens.y);
        if (dot(lens, leave.xyz) > leave.w) { _geometry.position.xyz = float3(0., 0., -40.); }

        """
    private static let beams = """
        #pragma body
        float3 p = (scn_frame.inverseViewTransform * float4(_surface.position, 1.)).xyz;
        float3 n = normalize((scn_frame.inverseViewTransform * float4(_surface.normal, 0.)).xyz);
        float3 day = _surface.diffuse.rgb;
        float3 lamp = lampLight(p, n, beams, red, turns * relay) * mix(1., .10, daylight);
        _surface.diffuse = float4(mix(_surface.emission.rgb, day, daylight) + sqrt(day) * day * lamp, 1.);
        _surface.emission = float4(0.);
        """
    private static let furniture = """
        texture2d<float, access::sample> dayLight;
        texture2d<float, access::sample> nightLight;
        texture2d<float, access::sample> daySheen;
        texture2d<float, access::sample> nightSheen;

        """ + GarageShade.lampLight + """
        #pragma body
        constexpr sampler soft(filter::linear, mip_filter::linear, address::clamp_to_edge);
        float3 p = (scn_frame.inverseViewTransform * float4(_surface.position, 1.)).xyz;
        float3 n = normalize((scn_frame.inverseViewTransform * float4(_surface.normal, 0.)).xyz);
        float2 uv = _surface.diffuseTexcoord;
        float3 light = mix(nightLight.sample(soft, uv).rgb, dayLight.sample(soft, uv).rgb, daylight) * 4.;
        float3 sheen = mix(nightSheen.sample(soft, uv).rgb, daySheen.sample(soft, uv).rgb, daylight);
        light += lampLight(p, n, beams, red, turns * relay) * mix(.8, .08, daylight);
        float3 seen = _surface.diffuse.rgb * light + sheen;
        // straight up to the knee, never clipped above
        float peak = max(seen.r, max(seen.g, seen.b)), over = max(peak - .62, 0.);
        _surface.diffuse = float4(seen * (over > 0. ? (.62 + .35 * over / (over + .35)) / peak : 1.), 1.);
        _surface.emission = float4(0.);
        """
    /// Limewash over brick, worn through here and there, above a dado in the green of the cabinets.
    private static let bricks = """
        texture2d<float, access::sample> brick;
        texture2d<float, access::sample> concrete;

        """ + GarageShade.lampLight + """
        #pragma body
        constexpr sampler tile(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(8));
        float3 p = (scn_frame.inverseViewTransform * float4(_surface.position, 1.)).xyz;
        float3 n = normalize((scn_frame.inverseViewTransform * float4(_surface.normal, 0.)).xyz);
        bool side = abs(n.x) > .5;
        float2 q = float2(side ? p.z : p.x, -p.y);
        float4 raw = brick.sample(tile, q / 1.16);
        float slow = concrete.sample(tile, q / 6.3 + (side ? .13 : .57)).a;
        float mid = concrete.sample(tile, q / 1.9 + .31).a;
        float aa = max(length(_surface.position) * .0007, .0012);
        // the menu is written over the middle of the left wall: it stays whole
        float quiet = side && n.x > 0. ? smoothstep(-2.2, -.4, p.z) * smoothstep(3.4, 2.4, p.z) : 0.;
        float worn = slow * .62 + mid * .38 + .10 * (1. - raw.a) + .08 * smoothstep(2.3, 3.4, p.y) - .25 * quiet;
        float3 lime = float3(.775, .742, .672) * mix(1., raw.a * 1.18, .85) * (.90 + .16 * mid);
        float bare = smoothstep(.655, .705, worn);
        lime *= 1. - .22 * smoothstep(.57, .655, worn) * (1. - bare);
        lime = mix(lime, raw.rgb * .9 + .035, bare);
        float3 paint = float3(.272, .372, .312) * mix(1., raw.a * 1.2, .60) * (.88 + .24 * mid);
        float chip = smoothstep(.700, .715, slow * .35 + mid * .55 + .16 * (1. - raw.a) + .10 * smoothstep(.5, .1, p.y) - .1 * quiet);
        paint = mix(paint, float3(.50, .47, .41) * raw.a, chip);
        paint *= 1. - .30 * smoothstep(.30, .06, p.y) * (.4 + mid) * (1. - .7 * quiet);
        float3 band = float3(.060, .092, .076) * (.85 + .3 * mid);
        float waist = 1.12 + .0015 * sin(q.x * 9.);
        float3 albedo = mix(paint, lime, smoothstep(waist - aa, waist + aa, p.y));
        albedo = mix(albedo, band, smoothstep(aa, -aa, abs(p.y - waist - .016) - .016));
        float3 light = mix(_surface.emission.rgb * 1.3, _surface.diffuse.rgb * 2.6, daylight);
        float3 lamp = lampLight(p, n, beams, red, turns * relay) * mix(1., .10, daylight);
        _surface.diffuse = float4(albedo * (light + lamp * .8), 1.);
        _surface.emission = float4(0.);
        """
    /// Old glass: a low sun behind the trees by day, the last blue and the lights of the street by night.
    private static let panes = """
        #pragma body
        float3 p = (scn_frame.inverseViewTransform * float4(_surface.position, 1.)).xyz;
        float hill = 1.62 + .16 * sin(p.x * 1.3 + 1.) + .09 * sin(p.x * 3.1) + .05 * sin(p.x * 7.);
        float tree = smoothstep(hill + .22, hill - .18, p.y);
        float glare = exp(-1.1 * length((p.xy - float2(-1.9, 2.35)) * float2(.55, 1.)));
        float3 day = mix(float3(1., .93, .80), float3(.86, .94, 1.), smoothstep(1.7, 2.8, p.y)) * .94 + float3(.42, .30, .14) * glare;
        day = mix(day, float3(.50, .54, .34) + float3(.30, .20, .06) * glare, tree * .82);
        float3 night = mix(float3(.040, .092, .225), float3(.010, .026, .100), smoothstep(1.4, 2.8, p.y)) * (1. - .72 * tree);
        for (int k = 0; k < 14; k++) {
            float f = float(k);
            float2 c = float2(-4.6 + .70 * f + .2 * sin(f * 5.), 1.62 + .15 * sin(f * 2.4));
            float r = length(p.xy - c) / (.035 + .018 * sin(f * 3.));
            night += smoothstep(1.4, .5, r) * (k % 5 == 0 ? float3(1.1, .22, .08) : float3(1.5, .85, .30)) * .6;
        }
        float3 lamp = lampLight(p, float3(0., 0., 1.), beams, red, turns * relay);
        _surface.diffuse = float4(mix(night, day, daylight) + lamp * .22, 1.);
        """
    /// Seen across, the sheet glows; along its plane it fades, so that it never shows as a sheet.
    private static let dust = """
        #pragma arguments
        float daylight;
        #pragma body
        float2 t = _surface.diffuseTexcoord;
        float3 p = (scn_frame.inverseViewTransform * float4(_surface.position, 1.)).xyz;
        float facing = abs(dot(normalize(_surface.normal), normalize(_surface.view)));
        float drift = .72 + .28 * sin(p.x * 5. + p.y * 9. + 2. * sin(p.z * 2.3));
        float g = smoothstep(0., .10, t.x) * pow(saturate(1. - t.x), 1.4) * smoothstep(0., .16, t.y) * smoothstep(1., .84, t.y);
        // from the facade itself, or inside a beam, there is nothing to see
        g *= smoothstep(-5.8, -3.5, scn_frame.inverseViewTransform[3].z) * smoothstep(.8, 3., length(_surface.position));
        g *= drift * smoothstep(.15, .7, facing) * smoothstep(.0, .25, p.y);
        _surface.diffuse = float4(mix(float3(.004, .009, .022), float3(.115, .082, .042), daylight) * g, 1.);
        """
    private static let tube = """
        #pragma arguments
        float daylight;
        float3 dayTint;
        float3 nightTint;
        #pragma body
        _surface.diffuse = float4(mix(nightTint, dayTint, daylight), 1.);
        """
}
