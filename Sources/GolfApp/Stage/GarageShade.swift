import AppKit
import GolfCore
import Metal
import SceneKit

/// Light of the car on its surroundings, shared by the floor, the walls and the furniture.
/// The light of the room itself is baked, see Art/garage.py.
@MainActor enum GarageShade {
    static func file(_ name: String, _ type: String) -> URL? { Bundle.module.url(forResource: name, withExtension: type) }

    /// Pictures already compressed for the graphics chip, with their smaller sizes: see Art/garage_textures.swift.
    static func texture(_ name: String) -> MTLTexture? {
        if let map = loaded[name] { return map }
        // The unpacked copy goes at once: up to 87 MB for one picture.
        let map = autoreleasepool { unpack(name) }
        loaded[name] = map
        return map
    }
    private static var loaded = [String: MTLTexture]()

    private static func unpack(_ name: String) -> MTLTexture? {
        guard let url = file(name, "bc7"), let device = MTLCreateSystemDefaultDevice(), let pack = try? Data(contentsOf: url, options: .mappedIfSafe), pack.count > 20 else { return nil }
        func number(_ place: Int) -> Int { pack[(4 + place * 4)..<(8 + place * 4)].reversed().reduce(0) { $0 << 8 | Int($1) } }
        guard let blocks = try? (pack.dropFirst(20) as NSData).decompressed(using: .lzfse) else { return nil }
        let shape = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: number(3) == 1 ? .bc7_rgbaUnorm_srgb : .bc7_rgbaUnorm, width: number(0), height: number(1), mipmapped: false)
        shape.mipmapLevelCount = number(2)
        shape.usage = .shaderRead
        guard let map = device.makeTexture(descriptor: shape) else { return nil }
        var place = 0
        for level in 0..<number(2) {
            let w = max(1, number(0) >> level), h = max(1, number(1) >> level), row = (w + 3) / 4 * 16, size = row * ((h + 3) / 4)
            guard place + size <= blocks.length else { return nil }
            map.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: level, withBytes: blocks.bytes + place, bytesPerRow: row)
            place += size
        }
        return map
    }

    /// Values read by `lampLight`. `turns` follows the relay: front left, front right, rear left, rear right.
    static func apply(_ twin: Twin, hidden: Bool, to materials: [SCNMaterial]) {
        var beams = SCNVector4Zero, turns = SCNVector4Zero
        var red: CGFloat = 0
        if !hidden {
            for lamp in Lamp.allCases where lamp.state(in: twin) != .off {
                let left = lamp.side == .left
                switch lamp.function {
                case .dipped: beams.x = 1
                case .main: beams.y = 1
                case .fog: beams.z = 1
                case .reverse: beams.w = 0.5
                case .position: beams.x = max(beams.x, 0.03)
                case .tail: red = max(red, 0.16)
                case .rearFog: red = max(red, 0.7)
                case .brake: red = 1
                case .frontIndicator: if left { turns.x = 1 } else { turns.y = 1 }
                case .rearIndicator: if left { turns.z = 1 } else { turns.w = 1 }
                case .repeater: break
                }
            }
        }
        for material in materials {
            material.setValue(NSValue(scnVector4: beams), forKey: "beams")
            material.setValue(Float(red), forKey: "red")
            material.setValue(NSValue(scnVector4: turns), forKey: "turns")
        }
    }

    /// Same rhythm as the bulbs in `Emitter`.
    static func flash(_ on: Bool, epoch: CFTimeInterval, on materials: [SCNMaterial]) {
        for material in materials {
            material.removeAnimation(forKey: "flash")
            material.setValue(Float(1), forKey: "relay")
            guard on else { continue }
            let pulse = CAKeyframeAnimation(keyPath: "relay")
            pulse.values = [0, 1, 1, 0, 0]
            pulse.keyTimes = [0, 0.06, 0.49, 0.57, 1]
            pulse.duration = 0.70
            pulse.beginTime = epoch
            pulse.repeatCount = .infinity
            material.addAnimation(pulse, forKey: "flash")
        }
    }

    static let arguments = """
        #pragma arguments
        float daylight;
        float relay;
        float red;
        float4 beams;
        float4 turns;

        """

    /// Headlamps aimed for driving on the right: flat cut-off, rising to the kerb. Everything in world space.
    static let lampLight = """
        #pragma declaration
        float3 lampLight(float3 p, float3 n, float4 beams, float red, float4 turns) {
            float3 sum = float3(0.);
            for (int k = 0; k < 2; k++) {
                float side = k == 0 ? 1. : -1.;
                float3 v = p - float3(side * .55, .66, 2.00);
                float d2 = dot(v, v);
                float facing = max(0., -dot(n, v / sqrt(d2)));
                if (v.z > .02 && facing > 0.) {
                    float ax = v.x / v.z, ay = v.y / v.z;
                    float edge = -.010 + .27 * clamp(-ax, 0., .45);
                    float low = smoothstep(edge + .010, edge - .022, ay) * exp(-1.9 * ax * ax) * (.30 + 1.25 * exp(9. * min(ay - edge, 0.)));
                    float high = 2.1 * exp(-9. * ax * ax - 26. * (ay - .02) * (ay - .02));
                    float fog = .7 * smoothstep(-.03, -.07, ay) * exp(-.8 * ax * ax);
                    float fall = facing * 26. / (d2 + 1.5) * smoothstep(.25, 1.7, v.z);
                    sum += (beams.x * low + beams.y * high + beams.z * fog) * fall * float3(1., .90, .72);
                    sum += (k == 0 ? turns.x : turns.y) * facing * .9 * smoothstep(0., 1.4, v.z) / (d2 + .25) * float3(1., .36, .02);
                }
                float3 r = p - float3(side * .56, .80, -2.02);
                float e2 = dot(r, r);
                float behind = max(0., -dot(n, r / sqrt(e2)));
                if (r.z < -.02) {
                    float lobe = behind * (.35 + .65 * -r.z / sqrt(e2)) / (e2 + .35) * smoothstep(0., .9, -r.z);
                    sum += lobe * (red * 1.5 * float3(1., .025, .012) + beams.w * 1.8 * float3(1., .93, .82)
                                   + (k == 0 ? turns.z : turns.w) * 1.3 * float3(1., .36, .02));
                }
            }
            return sum;
        }

        """
}
