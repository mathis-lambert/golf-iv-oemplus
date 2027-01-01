import Accelerate
import AppKit
import CoreText

/// Fixed artwork, drawn once on every core. The model loader asks for it early, off the main thread.
struct ClusterArt: @unchecked Sendable {
    static let shared = ClusterArt()
    let tachometer, speedometer, gauges: CGImage
    let lamps: [ClusterLamp: CGImage]

    private init() {
        let symbols = ClusterLamp.allCases.filter { $0 != .display }
        nonisolated(unsafe) var pictures = [CGImage?](repeating: nil, count: symbols.count + 3)
        pictures.withUnsafeMutableBufferPointer { buffer in
            nonisolated(unsafe) let slots = buffer
            DispatchQueue.concurrentPerform(iterations: slots.count) { index in
                slots[index] = switch index {
                case 0: ClusterPrint.tachometer()
                case 1: ClusterPrint.speedometer()
                case 2: ClusterPrint.gauges()
                default: ClusterPrint.lamp(symbols[index - 3])
                }
            }
        }
        tachometer = pictures[0]!
        speedometer = pictures[1]!
        gauges = pictures[2]!
        lamps = Dictionary(uniqueKeysWithValues: symbols.enumerated().map { ($1, pictures[$0 + 3]!) })
    }
}

/// Artwork of the cluster, drawn in millimetres. Ink masks: red channel for the white ink,
/// green for the red ink, blue for the light leaking around both.
enum ClusterPrint {
    static let topSpeed = 260.0
    /// Diesel tachometer. A petrol one goes to 7,000 or 8,000.
    static let topRevs = 6000.0
    static let start = 220.0
    static let sweep = 260.0
    static let dial = 107.4
    static let lcd = CGSize(width: 38, height: 14.8)
    static let columns = 84, pitch = 0.48
    static func rows(_ large: Bool) -> Int { large ? 124 : 54 }

    private static let white = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
    private static let red = CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)

    private static func canvas(_ width: Double, _ height: Double, scale: Double, _ draw: (CGContext) -> Void) -> CGContext {
        let ink = CGContext(
            data: nil, width: Int(width * scale), height: Int(height * scale), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ink.setFillColor(.black)
        ink.fill(CGRect(x: 0, y: 0, width: ink.width, height: ink.height))
        ink.translateBy(x: Double(ink.width) / 2, y: Double(ink.height) / 2)
        ink.scaleBy(x: scale, y: scale)
        draw(ink)
        return ink
    }

    /// Fills the blue channel with a wide blur of the ink.
    private static func halo(_ ink: CGContext, radius: Double) -> CGImage {
        let factor = 8
        let w = ink.width / factor, h = ink.height / factor
        let small = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
            space: ink.colorSpace!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        small.interpolationQuality = .medium
        small.draw(ink.makeImage()!, in: CGRect(x: 0, y: 0, width: w, height: h))
        let pixels = small.data!.assumingMemoryBound(to: UInt8.self)
        var plane = (0..<w * h).map { max(pixels[$0 * 4], pixels[$0 * 4 + 1]) }
        var blurred = plane
        let kernel = UInt32(radius * Double(w) / Double(ink.width)) | 1
        plane.withUnsafeMutableBytes { from in
            blurred.withUnsafeMutableBytes { to in
                var a = vImage_Buffer(data: from.baseAddress!, height: UInt(h), width: UInt(w), rowBytes: w)
                var b = vImage_Buffer(data: to.baseAddress!, height: UInt(h), width: UInt(w), rowBytes: w)
                vImageTentConvolve_Planar8(&a, &b, nil, 0, 0, kernel, kernel, 0, vImage_Flags(kvImageEdgeExtend))
            }
        }
        for i in 0..<w * h {
            pixels[i * 4] = 0
            pixels[i * 4 + 1] = 0
            pixels[i * 4 + 2] = blurred[i]
            pixels[i * 4 + 3] = 255
        }
        ink.saveGState()
        ink.concatenate(ink.ctm.inverted())
        ink.setBlendMode(.plusLighter)
        ink.interpolationQuality = .high
        ink.draw(small.makeImage()!, in: CGRect(x: 0, y: 0, width: ink.width, height: ink.height))
        ink.restoreGState()
        return ink.makeImage()!
    }

    private static func write(_ text: String, x: Double, y: Double, cap: Double, in ink: CGContext, font: String = "Futura-Medium", stretch: Double = 1) {
        let face = CTFontCreateWithName(font as CFString, 10, nil)
        let glyphs = ClusterSymbols.text(text, font: face)
        let box = glyphs.boundingBoxOfPath
        let k = cap / CTFontGetCapHeight(face)
        ink.saveGState()
        ink.translateBy(x: x, y: y)
        ink.scaleBy(x: k * stretch, y: k)
        ink.translateBy(x: -box.midX, y: -CTFontGetCapHeight(face) / 2)
        ink.addPath(glyphs)
        ink.fillPath()
        if cap > 3 {
            // The printed numerals are a touch lighter than the font.
            ink.addPath(glyphs)
            ink.setStrokeColor(.black)
            ink.setLineWidth(0.16 / k)
            ink.strokePath()
        }
        ink.restoreGState()
    }

    private static func tick(_ degrees: Double, from r0: Double, to r1: Double, width: Double, in ink: CGContext) {
        ink.saveGState()
        ink.rotate(by: degrees * .pi / 180)
        ink.fill(CGRect(x: r0, y: -width / 2, width: r1 - r0, height: width))
        ink.restoreGState()
    }

    static func tachometer() -> CGImage {
        halo(canvas(dial, dial, scale: 16.7) { ink in
            let last = Int(topRevs / 100)
            for step in 0...last {
                let danger = step >= last - 11
                guard danger || step % 2 == 0 else { continue }
                let numbered = step % 10 == 0
                ink.setFillColor(danger && !(numbered && step < last) ? red : white)
                tick(start - sweep * Double(step) / Double(last), from: numbered ? 44.6 : 46.2, to: 51.2, width: numbered || danger ? 1.4 : 0.44, in: ink)
            }
            ink.setFillColor(white)
            for number in stride(from: 0, through: last, by: 10) {
                let angle = (start - sweep * Double(number) / Double(last)) * .pi / 180
                write("\(number)", x: 38 * cos(angle), y: 38 * sin(angle), cap: 5.6, in: ink)
            }
            write("1/min", x: -34.4, y: -14.8, cap: 2.3, in: ink)
            write("x100", x: -34.4, y: -18.4, cap: 2.3, in: ink)
        }, radius: 105)
    }

    static func speedometer() -> CGImage {
        halo(canvas(dial, dial, scale: 16.7) { ink in
            for speed in stride(from: 0, through: Int(topSpeed), by: 10) {
                let numbered = speed % 20 == 0
                ink.setFillColor(speed == 30 || speed == 50 ? red : white)
                tick(start - sweep * Double(speed) / topSpeed, from: numbered ? 44.6 : 46.2, to: 51.2,
                     width: numbered ? 1.4 : speed == 30 || speed == 50 ? 1.1 : 0.44, in: ink)
            }
            ink.setFillColor(white)
            for speed in stride(from: 0, through: Int(topSpeed), by: 20) {
                let angle = (start - sweep * Double(speed) / topSpeed) * .pi / 180
                let r = speed < 100 ? 38.4 : 36.9
                write("\(speed)", x: r * cos(angle), y: r * sin(angle), cap: 5.2, in: ink)
            }
            write("km/h", x: -30.6, y: -19.4, cap: 2.5, in: ink)
        }, radius: 105)
    }

    /// Both small gauges on one plate, 84 by 40 mm, centred between the spindles, 14 mm above them.
    static let pod = CGSize(width: 84, height: 40)
    static func gauges() -> CGImage {
        halo(canvas(pod.width, pod.height, scale: 14) { ink in
            for (x, fuel) in [(-21.3, false), (21.3, true)] {
                ink.saveGState()
                ink.translateBy(x: x, y: -14)
                for step in 0...10 {
                    let angle = gaugeStart - gaugeSweep * Double(step) / 10
                    let major = step % 5 == 0
                    ink.setFillColor((fuel ? step <= 1 : step >= 9) ? red : white)
                    tick(angle, from: major ? 18.2 : 19.2, to: 22.8, width: major ? 1.25 : 0.44, in: ink)
                }
                ink.setFillColor(white)
                if fuel {
                    write("1/2", x: 0.4, y: 14.8, cap: 3.4, in: ink)
                    write("1/1", x: 13, y: 8.8, cap: 3.4, in: ink)
                } else {
                    write("90", x: 0, y: 14.8, cap: 3.8, in: ink)
                    write("130", x: 10.6, y: 8.8, cap: 3.4, in: ink)
                    write("°C", x: 16.6, y: 9.4, cap: 2.1, in: ink)
                }
                ink.translateBy(x: -13.2, y: 6.4)
                ink.scaleBy(x: 0.26, y: 0.26)
                ink.addPath(ClusterSymbols.path(fuel ? .fuel : .temperature))
                ink.fillPath()
                ink.restoreGState()
            }
        }, radius: 80)
    }
    static let gaugeStart = 137.0
    static let gaugeSweep = 94.0

    /// Colour picture of a lamp with its halo, on black.
    static func lamp(_ lamp: ClusterLamp) -> CGImage {
        // The pictogram fills half of the picture.
        let side = 384.0, scale = side / 40
        let color = lamp.color.usingColorSpace(.sRGB)!
        return canvas(side, side, scale: 1) { ink in
            ink.scaleBy(x: scale, y: scale)
            let path = ClusterSymbols.path(lamp)
            for (blur, strength) in [(78.0, 0.42), (24.0, 0.5)] {
                ink.saveGState()
                ink.setShadow(offset: .zero, blur: blur, color: color.withAlphaComponent(strength).cgColor)
                ink.setFillColor(color.cgColor)
                ink.addPath(path)
                ink.fillPath()
                ink.restoreGState()
            }
            // A bulb is brighter in the middle of its cell.
            ink.addPath(path)
            ink.clip()
            let hot = color.blended(withFraction: 0.2, of: .white)!
            let shades = CGGradient(colorsSpace: ink.colorSpace, colors: [hot.cgColor, color.cgColor] as CFArray, locations: [0, 1])!
            ink.drawRadialGradient(shades, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 11, options: .drawsAfterEndLocation)
        }.makeImage()!
    }

    // MARK: Liquid crystal

    private static let segments: [Character: String] = [
        "0": "abcdef", "1": "bc", "2": "abged", "3": "abgcd", "4": "fgbc", "5": "afgcd", "6": "afgedc", "7": "abc", "8": "abcdefg", "9": "abcdfg",
    ]

    /// Slanted seven-segment digits, right aligned on x. Red channel lit, green the idle segments.
    private static func digits(_ text: String, x: Double, y: Double, height: Double, in ink: CGContext) {
        let w = height * 0.5, t = height * 0.125, gap = height * 0.022
        func bar(_ key: Character) -> CGPath {
            let h = height / 2
            let (x0, y0, x1, y1): (Double, Double, Double, Double) = switch key {
            case "a": (0, height, w, height)
            case "b": (w, height, w, h)
            case "c": (w, h, w, 0)
            case "d": (0, 0, w, 0)
            case "e": (0, h, 0, 0)
            case "f": (0, height, 0, h)
            default: (0, h, w, h)
            }
            let flat = y0 == y1, half = t / 2
            let path = CGMutablePath()
            if flat {
                path.addLines(between: [(x0 + gap, y0), (x0 + gap + half, y0 + half), (x1 - gap - half, y0 + half), (x1 - gap, y0), (x1 - gap - half, y0 - half), (x0 + gap + half, y0 - half)].map { CGPoint(x: $0.0, y: $0.1) })
            } else {
                path.addLines(between: [(x0, y0 - gap), (x0 + half, y0 - gap - half), (x0 + half, y1 + gap + half), (x0, y1 + gap), (x0 - half, y1 + gap + half), (x0 - half, y0 - gap - half)].map { CGPoint(x: $0.0, y: $0.1) })
            }
            path.closeSubpath()
            return path
        }
        var left = x
        for character in text.reversed() {
            let narrow = character == ":" || character == "."
            left -= height * (narrow ? 0.28 : 0.76)
            ink.saveGState()
            ink.translateBy(x: left, y: y - height / 2)
            ink.concatenate(CGAffineTransform(a: 1, b: 0, c: 0.1, d: 1, tx: 0, ty: 0))
            if narrow {
                ink.setFillColor(white)
                for dot in character == ":" ? [height * 0.28, height * 0.72] : [0] {
                    ink.fill(CGRect(x: height * 0.02, y: dot - t / 2, width: t * 1.1, height: t * 1.1))
                }
            } else {
                for key in "abcdefg" {
                    ink.setFillColor(segments[character]?.contains(key) == true ? white : red)
                    ink.addPath(bar(key))
                    ink.fillPath()
                }
            }
            ink.restoreGState()
        }
    }

    static func clock(_ text: String) -> CGImage {
        canvas(lcd.width, lcd.height, scale: 14) { digits(text, x: 11.6, y: 0, height: 7.4, in: $0) }.makeImage()!
    }

    static func odometer(total: String, trip: String) -> CGImage {
        canvas(lcd.width, lcd.height, scale: 14) { ink in
            digits(total, x: 16.4, y: 3.25, height: 4.9, in: ink)
            digits(trip, x: 16.4, y: -3.55, height: 4.9, in: ink)
            ink.setFillColor(white)
            write("km", x: -14.6, y: -4.6, cap: 2.1, in: ink, font: "HelveticaNeue-Medium")
        }.makeImage()!
    }

    // MARK: Dot matrix

    enum Message: Equatable {
        case off, check
        case idle(outside: Double)
        case speed(Int, outside: Double)
        case doors([Bool])
        case radio(String, String)
        case warning(ClusterLamp, String)
    }

    /// Red centre screen, one rounded square per dot.
    static func matrix(_ message: Message, large: Bool) -> CGImage {
        var dots = Set<SIMD2<Int>>()
        let rows = rows(large)
        func plot(_ text: String, y: Int, size: Int = 1) {
            let glyphs = text.map { font[$0] ?? [0, 0, 0] }
            let width = (glyphs.reduce(-1) { $0 + $1.count + 1 }) * size
            var left = (columns - width) / 2
            for glyph in glyphs {
                for (i, bits) in glyph.enumerated() {
                    for j in 0..<8 where bits >> j & 1 == 1 {
                        for a in 0..<size { for b in 0..<size { dots.insert([left + i * size + a, y + j * size + b]) } }
                    }
                }
                left += (glyph.count + 1) * size
            }
        }
        func line(_ y: Int) { for x in 3..<columns - 3 { dots.insert([x, y]) } }
        func degrees(_ value: Double) -> String { (value < 0 ? "-" : "+") + String(format: "%.1f", abs(value)).replacingOccurrences(of: ".", with: ",") + "°C" }
        /// Seen from above, nose up. `open` in the order of `Door`.
        func car(_ open: [Bool], y: Int, size: Int) {
            func dot(_ x: Int, _ j: Int) {
                for a in 0..<size { for b in 0..<size { dots.insert([(columns - 13 * size) / 2 + x * size + a, y + j * size + b]) } }
            }
            let side = Array(2...24)
            for j in side { dot(0, j); dot(12, j) }
            for x in 2...10 { dot(x, 0); dot(x, 26) }
            for (x, j) in [(1, 1), (11, 1), (1, 25), (11, 25)] { dot(x, j) }
            for x in 3...9 { dot(x, 7); dot(x, 20) }
            for (x, j) in [(2, 8), (10, 8), (2, 19), (10, 19)] { dot(x, j) }
            for (index, open) in open.enumerated() where open {
                let j = index < 2 ? 9 : 15
                for step in 1...7 { for thick in 0...1 { dot(index % 2 == 0 ? -step : 12 + step, j + step / 2 + thick) } }
            }
        }
        let count = if case .doors(let open) = message { open.filter { $0 }.count } else { 0 }
        let door = (count > 1 ? "PORTES" : "PORTE", count > 1 ? "OUVERTES" : "OUVERTE")
        switch message {
        case .off: break
        case .check:
            plot("CONTROLE", y: large ? 34 : 7)
            plot("OK", y: large ? 54 : 25, size: 3)
        case .idle(let outside):
            if large {
                car([], y: 14, size: 2)
                line(80)
                plot("EXTERIEUR", y: 87)
                plot(degrees(outside), y: 102, size: 2)
            } else {
                plot("EXTERIEUR", y: 7)
                line(19)
                plot(degrees(outside), y: 29, size: 2)
            }
        case .speed(let speed, let outside):
            plot("\(speed)", y: large ? 18 : 4, size: large ? 4 : 3)
            plot("km/h", y: large ? 54 : 28)
            line(large ? 80 : 40)
            if large { plot("EXTERIEUR", y: 87) }
            plot(degrees(outside), y: large ? 102 : 44, size: large ? 2 : 1)
        case .radio(let band, let station):
            plot(band, y: large ? 22 : 7)
            line(large ? 35 : 19)
            plot(station, y: large ? 48 : 26, size: 2)
            plot("MHz", y: large ? 70 : 44)
        case .doors(let open):
            car(open, y: large ? 16 : 3, size: large ? 2 : 1)
            line(large ? 80 : 33)
            plot(door.0, y: large ? 90 : 36)
            plot(door.1, y: large ? 103 : 45)
        case .warning(let lamp, let text):
            let side = 44
            let picture = canvas(Double(side), Double(side), scale: 1) { ink in
                ink.scaleBy(x: 2.1, y: 2.1)
                ink.setFillColor(white)
                ink.addPath(ClusterSymbols.path(lamp))
                ink.fillPath()
            }
            let pixels = picture.data!.assumingMemoryBound(to: UInt8.self)
            for y in 0..<side { for x in 0..<side where pixels[y * picture.bytesPerRow + x * 4] > 118 { dots.insert([x + (columns - side) / 2, y + 22]) } }
            line(80)
            for (index, word) in text.split(separator: " ").enumerated() { plot(String(word), y: 90 + 13 * index) }
        }
        return canvas(Double(columns), Double(rows), scale: 10) { ink in
            ink.translateBy(x: -Double(columns) / 2, y: Double(rows) / 2)
            for lit in [false, true] {
                ink.setFillColor(lit ? white : red)
                for y in 0..<rows { for x in 0..<columns where dots.contains([x, y]) == lit {
                    ink.fill(CGRect(x: Double(x) + 0.06, y: -Double(y) - 0.94, width: 0.88, height: 0.88))
                } }
            }
        }.makeImage()!
    }

    /// Columns of a 5 by 7 matrix, lowest bit on top.
    private static let font: [Character: [UInt8]] = [
        "0": [0x3E, 0x51, 0x49, 0x45, 0x3E], "1": [0x00, 0x42, 0x7F, 0x40, 0x00], "2": [0x42, 0x61, 0x51, 0x49, 0x46], "3": [0x21, 0x41, 0x45, 0x4B, 0x31],
        "4": [0x18, 0x14, 0x12, 0x7F, 0x10], "5": [0x27, 0x45, 0x45, 0x45, 0x39], "6": [0x3C, 0x4A, 0x49, 0x49, 0x30], "7": [0x01, 0x71, 0x09, 0x05, 0x03],
        "8": [0x36, 0x49, 0x49, 0x49, 0x36], "9": [0x06, 0x49, 0x49, 0x29, 0x1E], "A": [0x7E, 0x11, 0x11, 0x11, 0x7E], "B": [0x7F, 0x49, 0x49, 0x49, 0x36],
        "C": [0x3E, 0x41, 0x41, 0x41, 0x22], "D": [0x7F, 0x41, 0x41, 0x22, 0x1C], "E": [0x7F, 0x49, 0x49, 0x49, 0x41], "F": [0x7F, 0x09, 0x09, 0x09, 0x01],
        "G": [0x3E, 0x41, 0x49, 0x49, 0x3A], "I": [0x41, 0x7F, 0x41], "K": [0x7F, 0x08, 0x14, 0x22, 0x41], "L": [0x7F, 0x40, 0x40, 0x40, 0x40], "M": [0x7F, 0x02, 0x0C, 0x02, 0x7F],
        "N": [0x7F, 0x04, 0x08, 0x10, 0x7F], "O": [0x3E, 0x41, 0x41, 0x41, 0x3E], "Q": [0x3E, 0x41, 0x51, 0x21, 0x5E], "P": [0x7F, 0x09, 0x09, 0x09, 0x06], "R": [0x7F, 0x09, 0x19, 0x29, 0x46],
        "S": [0x46, 0x49, 0x49, 0x49, 0x31], "T": [0x01, 0x01, 0x7F, 0x01, 0x01], "U": [0x3F, 0x40, 0x40, 0x40, 0x3F], "V": [0x1F, 0x20, 0x40, 0x20, 0x1F],
        "X": [0x63, 0x14, 0x08, 0x14, 0x63], "H": [0x7F, 0x08, 0x08, 0x08, 0x7F], "k": [0x7F, 0x10, 0x28, 0x44], "m": [0x7C, 0x04, 0x18, 0x04, 0x78],
        "h": [0x7F, 0x08, 0x04, 0x04, 0x78], "z": [0x44, 0x64, 0x54, 0x4C, 0x44], "/": [0x20, 0x10, 0x08, 0x04, 0x02], "+": [0x08, 0x08, 0x3E, 0x08, 0x08],
        "-": [0x08, 0x08, 0x08, 0x08, 0x08], ",": [0xA0, 0x60], "°": [0x02, 0x05, 0x02],
    ]
}
