import AppKit
import SceneKit

/// Printed or woven colours. The relief comes from `Grain`.
extension CabinRig {
    /// Burr walnut: dark veins bent around knots, in linear light.
    static let walnut = texture { x, y in
        let bendX = wave(x, y, 3, 1) + 0.5 * wave(x, y, 7, 2)
        let bendY = wave(x, y, 3, 3) + 0.5 * wave(x, y, 7, 4)
        let u = x + 0.10 * bendX, v = y + 0.10 * bendY
        let vein = 0.5 + 0.5 * sin(2 * .pi * (4 * v + 1.3 * bendX + 0.6 * wave(u, v, 14, 5)))
        let figure = 0.5 + 0.5 * wave(u, v, 6, 6)
        let fibre = wave(u, v, 90, 7)
        let depth = min(1, max(0, 0.55 * figure + 0.35 * pow(vein, 1.6) + 0.10 * fibre + 0.05))
        return mix(SIMD3(0.018, 0.005, 0.002), SIMD3(0.155, 0.047, 0.014), depth)
    }

    static let brushed = texture { x, y in
        let line = 0.6 * wave(x * 0.02, y, 200, 8) + 0.4 * wave(x * 0.03, y, 90, 9)
        return SIMD3(0.50, 0.51, 0.53) * (1 + 0.16 * line)
    }

    private static func mix(_ a: SIMD3<Double>, _ b: SIMD3<Double>, _ t: Double) -> SIMD3<Double> { a + (b - a) * t }

    /// Tileable value noise between -1 and 1.
    private static func wave(_ x: Double, _ y: Double, _ count: Int, _ seed: Int) -> Double {
        let u = x * Double(count), v = y * Double(count)
        let i = Int(floor(u)), j = Int(floor(v))
        var a = u - floor(u), b = v - floor(v)
        a = a * a * (3 - 2 * a)
        b = b * b * (3 - 2 * b)
        func dot(_ i: Int, _ j: Int) -> Double {
            let p = ((i % count) + count) % count, q = ((j % count) + count) % count
            var h = UInt32(truncatingIfNeeded: p &* 374_761_393 &+ q &* 668_265_263 &+ seed &* 1_274_126_177)
            h = (h ^ (h >> 13)) &* 1_274_126_177
            return Double((h ^ (h >> 16)) & 65535) / 32767.5 - 1
        }
        let top = dot(i, j) * (1 - a) + dot(i + 1, j) * a
        let low = dot(i, j + 1) * (1 - a) + dot(i + 1, j + 1) * a
        return top * (1 - b) + low * b
    }

    /// One repeat, from a colour in linear light.
    private static func texture(_ color: (Double, Double) -> SIMD3<Double>) -> NSImage {
        let n = 384
        let image = NSImage(size: NSSize(width: n, height: n))
        guard
            let buffer = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 4 * n,
                bitsPerPixel: 32),
            let pixels = buffer.bitmapData
        else { return image }
        for j in 0..<n {
            for i in 0..<n {
                let rgb = color(Double(i) / Double(n), Double(j) / Double(n))
                let offset = (j * n + i) * 4
                for c in 0..<3 { pixels[offset + c] = UInt8(255 * pow(min(1, max(0, rgb[c])), 1 / 2.2)) }
                pixels[offset + 3] = 255
            }
        }
        image.addRepresentation(buffer)
        return image
    }
}
