import AppKit
import simd

// swift -O Art/garage_textures.swift [name ...] : pictures of .build/garage, compressed for the graphics chip.
// BC7, mode 6, with every smaller size, packed with LZFSE. A quarter of the memory of a decoded picture, and nothing to decode at launch.
// File: "GRG1", width, height, levels, 1 when the colours are sRGB, then the packed blocks of all levels. Read by GarageShade.texture.
let all = ["GarageWallsDay", "GarageWallsNight", "GaragePropsColor", "GaragePropsDay", "GaragePropsNight", "GarageSheenDay", "GarageSheenNight", "GarageCeilingDay", "GarageCeilingNight", "GarageFloorDay", "GarageFloorNight",
           "GarageKeptDay", "GarageKeptNight", "GarageShadow", "GarageBrick", "GarageConcrete", "GaragePit", "GarageMarks"]
let plain: Set = ["GarageMarks", "GarageKeptDay", "GarageKeptNight"]

struct Picture { var w: Int, h: Int, dots: [SIMD4<Float>] }

func read(_ name: String) -> Picture {
    let source = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: ".build/garage/\(name).png")))!
    let w = source.pixelsWide, h = source.pixelsHigh, n = source.samplesPerPixel, stride = source.bitsPerPixel / 8
    precondition(source.bitsPerSample == 8 && !source.isPlanar, name)
    var dots = [SIMD4<Float>](repeating: .one, count: w * h)
    for y in 0..<h {
        let row = source.bitmapData! + y * source.bytesPerRow
        for x in 0..<w {
            for c in 0..<min(n, 4) { dots[y * w + x][c] = Float(row[x * stride + c]) / 255 }
        }
    }
    return Picture(w: w, h: h, dots: dots)
}

func half(_ p: Picture, _ srgb: Bool) -> Picture {
    let w = max(1, p.w / 2), h = max(1, p.h / 2)
    var out = Picture(w: w, h: h, dots: .init(repeating: .zero, count: w * h))
    for y in 0..<h {
        for x in 0..<w {
            var sum = SIMD4<Float>.zero
            for (i, j) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
                let v = p.dots[min(p.h - 1, y * 2 + j) * p.w + min(p.w - 1, x * 2 + i)]
                sum += srgb ? SIMD4(v.x * v.x, v.y * v.y, v.z * v.z, v.w) : v
            }
            sum /= 4
            out.dots[y * w + x] = srgb ? SIMD4(sqrt(sum.x), sqrt(sum.y), sqrt(sum.z), sum.w) : sum
        }
    }
    return out
}

let weights: [Float] = [0, 4, 9, 13, 17, 21, 26, 30, 34, 38, 43, 47, 51, 55, 60, 64].map { $0 / 64 }

/// One subset, two ends of 7 bits and a shared low bit each, sixteen steps between them.
func block(_ d: [SIMD4<Float>]) -> (UInt64, UInt64) {
    let mean = d.reduce(.zero, +) / 16
    var axis = SIMD4<Float>(0.3, 0.6, 0.1, 0)
    for _ in 0..<6 {  // main direction of the sixteen colours
        var next = SIMD4<Float>.zero
        for v in d { next += (v - mean) * simd_dot(v - mean, axis) }
        let l = simd_length(next)
        if l < 1e-7 { break }
        axis = next / l
    }
    axis /= max(simd_length(axis), 1e-6)
    var lo = Float.infinity, hi = -Float.infinity
    for v in d { let t = simd_dot(v - mean, axis); lo = min(lo, t); hi = max(hi, t) }
    var a = mean + axis * lo, b = mean + axis * hi
    let opaque = d.allSatisfy { $0.w > 0.998 }
    func snap(_ v: SIMD4<Float>) -> (code: SIMD4<Int32>, low: Int32, value: SIMD4<Float>) {
        var best: (SIMD4<Int32>, Int32, SIMD4<Float>) = (.zero, 0, .zero), least = Float.infinity
        for p in (opaque ? 1 : 0)...1 as ClosedRange<Int32> {
            var code = SIMD4<Int32>.zero, value = SIMD4<Float>.zero
            for c in 0..<4 {
                let q = max(0, min(127, Int32(((v[c] * 255 - Float(p)) / 2).rounded())))
                code[c] = q
                value[c] = Float(q * 2 + p) / 255
            }
            let e = simd_length_squared(value - v)
            if e < least { least = e; best = (code, p, value) }
        }
        return best
    }
    var result: (UInt64, UInt64) = (0, 0), least = Float.infinity
    for _ in 0..<3 {
        let A = snap(a), B = snap(b)
        var steps = [Int](repeating: 0, count: 16), error: Float = 0
        let way = B.value - A.value, long = simd_length_squared(way)
        for (i, v) in d.enumerated() {
            let t = long > 0 ? simd_dot(v - A.value, way) / long : 0
            var k = max(0, min(15, Int((t * 15).rounded()))), e = Float.infinity
            for q in max(0, k - 1)...min(15, k + 1) {
                let f = simd_length_squared(A.value + way * weights[q] - v)
                if f < e { e = f; k = q }
            }
            steps[i] = k
            error += e
        }
        if error < least {
            least = error
            var (p, q, s) = (A, B, steps)
            if s[0] > 7 { swap(&p, &q); s = s.map { 15 - $0 } }
            var bits: (UInt64, UInt64) = (0, 0), at = 0
            func put(_ v: Int, _ n: Int) {
                let u = UInt64(v)
                if at < 64 { bits.0 |= u << UInt64(at); if at + n > 64 { bits.1 |= u >> UInt64(64 - at) } } else { bits.1 |= u << UInt64(at - 64) }
                at += n
            }
            put(64, 7)
            for c in 0..<4 { put(Int(p.code[c]), 7); put(Int(q.code[c]), 7) }
            put(Int(p.low), 1); put(Int(q.low), 1)
            put(s[0], 3)
            for k in 1..<16 { put(s[k], 4) }
            result = bits
        }
        // ends that fit these steps best
        var aa: Float = 0, bb: Float = 0, ab: Float = 0, ax = SIMD4<Float>.zero, bx = SIMD4<Float>.zero
        for (i, v) in d.enumerated() { let w = weights[steps[i]], u = 1 - w; aa += u * u; bb += w * w; ab += u * w; ax += v * u; bx += v * w }
        let det = aa * bb - ab * ab
        if abs(det) < 1e-6 { break }
        a = simd_clamp((ax * bb - bx * ab) / det, .zero, .one)
        b = simd_clamp((bx * aa - ax * ab) / det, .zero, .one)
    }
    return result
}

func compress(_ p: Picture) -> Data {
    let across = (p.w + 3) / 4, down = (p.h + 3) / 4
    var out = [UInt64](repeating: 0, count: across * down * 2)
    out.withUnsafeMutableBufferPointer { store in
        nonisolated(unsafe) let store = store
        // half of the cores: the Mac stays usable
        DispatchQueue.concurrentPerform(iterations: 4) { part in
            for y in stride(from: part, to: down, by: 4) {
                for x in 0..<across {
                    var d = [SIMD4<Float>]()
                    d.reserveCapacity(16)
                    for j in 0..<4 { for i in 0..<4 { d.append(p.dots[min(p.h - 1, y * 4 + j) * p.w + min(p.w - 1, x * 4 + i)]) } }
                    let bits = block(d)
                    store[(y * across + x) * 2] = bits.0
                    store[(y * across + x) * 2 + 1] = bits.1
                }
            }
        }
    }
    return out.withUnsafeBytes { Data($0) }
}

let chosen = CommandLine.arguments.count > 1 ? Array(CommandLine.arguments.dropFirst()) : all
for name in chosen {
    let srgb = !plain.contains(name)
    var level = read(name), blocks = Data(), count = 0
    let w = level.w, h = level.h
    while true {
        blocks += compress(level)
        count += 1
        if level.w <= 4 || level.h <= 4 { break }
        level = half(level, srgb)
    }
    var file = Data("GRG1".utf8)
    for v in [w, h, count, srgb ? 1 : 0] { withUnsafeBytes(of: UInt32(v).littleEndian) { file.append(contentsOf: $0) } }
    file += try (blocks as NSData).compressed(using: .lzfse) as Data
    try file.write(to: URL(fileURLWithPath: "Sources/GolfApp/Resources/\(name).bc7"))
    print(name, w, h, "levels", count, "memory", blocks.count / 1024, "kB, file", file.count / 1024, "kB")
}
