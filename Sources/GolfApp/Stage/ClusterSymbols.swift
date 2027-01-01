import CoreGraphics
import CoreText
import Foundation

/// Tell-tale pictograms after ISO 2575, drawn as vectors in a box from -10 to 10.
enum ClusterSymbols {
    static func path(_ lamp: ClusterLamp) -> CGPath {
        var pen = Pen()
        switch lamp {
        case .left: pen.fill([(-9, 0), (-0.5, 7.6), (-0.5, 3.6), (8.6, 3.6), (8.6, -3.6), (-0.5, -3.6), (-0.5, -7.6)])
        case .right: pen.fill([(9, 0), (0.5, 7.6), (0.5, 3.6), (-8.6, 3.6), (-8.6, -3.6), (0.5, -3.6), (0.5, -7.6)])
        case .beam:
            pen.dome(at: 0.4, 1)
            for y in stride(from: -5.0, through: 5, by: 2.5) { pen.line([(-9.4, y), (-2, y)]) }
        case .rearFog:
            pen.dome(at: -1.2, -1)
            for y in [-4.2, 0, 4.2] { pen.line([(1.4, y), (9.4, y)]) }
            pen.wave(x: 5.4)
        case .oil:
            pen.fill([(-5.2, 1.4), (1.6, 1.4), (4, -0.4), (8.4, 2.5), (9, 1.6), (3.4, -5), (-5.2, -5)])
            pen.line([(-1.9, 1), (-1.9, 3.7)])
            pen.line([(-4, 3.9), (0.2, 3.9)])
            pen.line([(-5, 0.3), (-7.6, 1.9), (-9, 0.2), (-5, -2.6)])
            pen.drop(x: 8.9, y: -3.1)
        case .battery:
            pen.outline(CGPath(roundedRect: CGRect(x: -8.4, y: -6, width: 16.8, height: 10.8), cornerWidth: 0.8, cornerHeight: 0.8, transform: nil))
            for x in [-6.3, 3.1] { pen.fill([(x, 5), (x + 3.2, 5), (x + 3.2, 7.2), (x, 7.2)]) }
            pen.line([(-6, -0.4), (-2.4, -0.4)])
            pen.line([(2.4, -0.4), (6, -0.4)])
            pen.line([(4.2, 1.4), (4.2, -2.2)])
        case .brake:
            pen.circle(0, 0, 5.6)
            pen.brackets(8.4)
            pen.bang(top: 3.2, bottom: -3)
        case .pads:
            pen.circle(0, 0, 5.2)
            for side in [0, Double.pi] { for cut in [-0.58, 0, 0.58] { pen.arc(0, 0, 8.3, side + cut - 0.17, side + cut + 0.17) } }
        case .abs:
            pen.circle(0, 0, 6.1)
            pen.brackets(8.8)
            pen.text("ABS", height: 3.5, width: 9.4)
        case .traction:
            pen.outline(Pen.polygon([(0, 4.6), (-4.7, -3.7), (4.7, -3.7)]))
            pen.bang(top: 1.9, bottom: -2.2, width: 1.2)
            pen.arc(0, -0.6, 8.6, 1.95, 7.2)
            pen.fill([(-6.9, 8.9), (-0.9, 9.4), (-3.9, 4.4)])
        case .airbag:
            // The bag on the left, the passenger thrown back in the seat.
            pen.disc(-4.4, 3.8, 3.9)
            pen.disc(3.6, 7, 2.1)
            pen.line([(5.2, 2.8), (4.6, -2.6), (-1.6, -2.4), (-4.8, -8)], 2.7)
            pen.line([(4.4, 2.2), (0.6, 0.4)], 1.5)
        case .belt:
            pen.disc(0, 6.8, 2.6)
            let band = Pen.stroke([(-7, -5.4), (4.6, 3.6)], 3.5)
            let body = CGMutablePath()
            body.move(to: CGPoint(x: -4.4, y: -8.6))
            body.addLine(to: CGPoint(x: -6, y: -0.6))
            body.addQuadCurve(to: CGPoint(x: -2.6, y: 3), control: CGPoint(x: -6.4, y: 3))
            body.addLine(to: CGPoint(x: 2.6, y: 3))
            body.addQuadCurve(to: CGPoint(x: 6, y: -0.6), control: CGPoint(x: 6.4, y: 3))
            body.addLine(to: CGPoint(x: 4.4, y: -8.6))
            body.closeSubpath()
            pen.add(body.subtracting(band))
            pen.line([(-6.6, -5), (4.2, 3.2)], 1.5)
        case .glow:
            var coil = [(-9.4, -3.6)]
            for step in 0...90 {
                let t = Double(step) / 90 * 6 * .pi
                coil.append((-6.3 + 12.6 * t / (6 * .pi) + 1.75 * sin(t), -3.6 * cos(t)))
            }
            pen.line(coil + [(9.4, -3.6)])
        case .engine:
            pen.outline(Pen.polygon([
                (-5.6, 2.9), (-3.8, 2.9), (-2.6, 4.1), (3.2, 4.1), (5, 1.9), (5.9, 1.9), (5.9, 0.4), (7.1, 0.4), (7.1, 2.1), (9.2, 2.1),
                (9.2, -5.4), (7.1, -5.4), (7.1, -3.6), (5.9, -3.6), (4.2, -6), (-2.4, -6), (-4.2, -3.8), (-5.6, -3.8),
            ]))
            pen.line([(-5.6, -0.4), (-8.6, -0.4)])
            pen.line([(-8.8, 2.2), (-8.8, -3)])
            pen.line([(0.4, 4.1), (0.4, 6.6)])
            pen.line([(-2.6, 6.8), (3.4, 6.8)])
        case .fuel:
            let body = CGPath(roundedRect: CGRect(x: -7, y: -7.6, width: 9, height: 15.6), cornerWidth: 1.4, cornerHeight: 1.4, transform: nil)
            pen.add(body.subtracting(CGPath(rect: CGRect(x: -5.2, y: 1.6, width: 5.4, height: 4.4), transform: nil)))
            pen.line([(-8.4, -7.9), (3.4, -7.9)], 1.5)
            pen.line([(2, 0.6), (4, 0.6), (4, -4.2), (5, -5.4), (6.6, -5.4), (7.6, -4.2), (7.6, 2.6), (4.2, 6.6)])
        case .temperature:
            pen.line([(-0.6, 8.2), (-0.6, -1.4)], 2.2)
            pen.disc(-0.6, -2.3, 2.5)
            for y in [7.2, 4.2, 1.2] { pen.line([(1.6, y), (4.8, y)]) }
            pen.ripple(from: -9.2, to: -4.6, y: -2.6)
            pen.ripple(from: 3.6, to: 9.2, y: -2.6)
            pen.ripple(from: -9.2, to: 9.2, y: -7)
        case .washer:
            pen.curve { p in
                p.move(to: CGPoint(x: -5, y: -7.6))
                p.addLine(to: CGPoint(x: -9.2, y: 0.8))
                p.addQuadCurve(to: CGPoint(x: 9.2, y: 0.8), control: CGPoint(x: 0, y: 5.4))
                p.addLine(to: CGPoint(x: 5, y: -7.6))
                p.addQuadCurve(to: CGPoint(x: -5, y: -7.6), control: CGPoint(x: 0, y: -5.4))
                p.closeSubpath()
            }
            pen.line([(0, -4), (0, 5.2)])
            for side in [-1.0, 1.0] {
                pen.curve { p in
                    p.move(to: CGPoint(x: 0, y: 4))
                    p.addQuadCurve(to: CGPoint(x: side * 5, y: 6), control: CGPoint(x: side * 1.4, y: 9.8))
                }
                pen.line([(side * 6.6, 5.2), (side * 7.6, 3.9)])
            }
        case .door:
            pen.outline(CGPath(roundedRect: CGRect(x: -3.9, y: -9, width: 7.8, height: 18), cornerWidth: 2.9, cornerHeight: 2.9, transform: nil))
            pen.line([(-2.2, 3.4), (2.2, 3.4)])
            pen.line([(-2, -5.4), (2, -5.4)])
            for side in [-1.0, 1.0] {
                pen.line([(side * 3.9, 2.6), (side * 9, -0.6)])
                pen.line([(side * 3.9, -2.4), (side * 8.2, -5.2)])
            }
        case .immobilizer:
            // A car over its key.
            pen.curve { p in
                p.move(to: CGPoint(x: -6.6, y: -1.4))
                p.addQuadCurve(to: CGPoint(x: -8.6, y: 1.9), control: CGPoint(x: -9.6, y: -0.8))
                p.addLine(to: CGPoint(x: -4.8, y: 3.2))
                p.addQuadCurve(to: CGPoint(x: 3.4, y: 6.4), control: CGPoint(x: -1.4, y: 6.8))
                p.addQuadCurve(to: CGPoint(x: 9.2, y: 1), control: CGPoint(x: 7.4, y: 5.4))
            }
            pen.circle(-2.6, -3.4, 2.5, 1.7)
            pen.line([(0, -3.4), (8.8, -3.4)], 1.7)
            pen.line([(6.2, -3.4), (6.2, -6)], 1.5)
            pen.line([(8.7, -3.4), (8.7, -6)], 1.5)
        case .trailer:
            for side in [-1.0, 1.0] { pen.outline(Pen.polygon([(side * 9.4, 0), (side * 5.6, 4.2), (side * 5.6, 2), (side * 3.4, 2), (side * 3.4, -2), (side * 5.6, -2), (side * 5.6, -4.2)]), 1.2) }
            pen.line([(-1.1, 2.4), (0.4, 3.8), (0.4, -4)], 1.7)
        case .cruise:
            pen.arc(0, -1.6, 7.6, -0.75, 2.35)
            pen.arc(0, -1.6, 7.6, 2.85, 3.9)
            pen.line([(0.6, -2.4), (-5.6, 5)], 1.4)
            pen.fill([(-9, 9), (-7.6, 3.6), (-3.8, 6.8)])
            for angle in [0.1, 0.85, 1.6] { pen.line([(5.2 * cos(angle), -1.6 + 5.2 * sin(angle)), (6.8 * cos(angle), -1.6 + 6.8 * sin(angle))], 1.1) }
        case .display:
            pen.outline(CGPath(roundedRect: CGRect(x: -9, y: -6, width: 18, height: 12), cornerWidth: 1, cornerHeight: 1, transform: nil))
        }
        return pen.path
    }

    static func text(_ string: String, font: CTFont) -> CGPath {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: [.init(kCTFontAttributeName as String): font]))
        let path = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            for index in 0..<CTRunGetGlyphCount(run) {
                var glyph = CGGlyph()
                var at = CGPoint.zero
                CTRunGetGlyphs(run, CFRange(location: index, length: 1), &glyph)
                CTRunGetPositions(run, CFRange(location: index, length: 1), &at)
                if let shape = CTFontCreatePathForGlyph(font, glyph, nil) { path.addPath(shape, transform: .init(translationX: at.x, y: at.y)) }
            }
        }
        return path
    }
}

private struct Pen {
    private(set) var path: CGPath = CGMutablePath()
    static let weight = 1.5

    static func polygon(_ points: [(Double, Double)]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
        return path
    }
    static func stroke(_ points: [(Double, Double)], _ width: Double) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
        return path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 4)
    }

    /// One union, so crossing strokes never punch a hole.
    mutating func add(_ shape: CGPath) {
        path = path.isEmpty ? shape.normalized(using: .winding) : path.union(shape.normalized(using: .winding), using: .winding)
    }
    mutating func fill(_ points: [(Double, Double)]) { add(Self.polygon(points)) }
    mutating func outline(_ shape: CGPath, _ width: Double = weight) {
        add(shape.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 4))
    }
    mutating func line(_ points: [(Double, Double)], _ width: Double = weight) { add(Self.stroke(points, width)) }
    mutating func curve(_ draw: (CGMutablePath) -> Void) {
        let shape = CGMutablePath()
        draw(shape)
        outline(shape)
    }
    mutating func disc(_ x: Double, _ y: Double, _ r: Double) { add(CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r), transform: nil)) }
    mutating func circle(_ x: Double, _ y: Double, _ r: Double, _ width: Double = weight) {
        outline(CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r), transform: nil), width)
    }
    mutating func arc(_ x: Double, _ y: Double, _ r: Double, _ from: Double, _ to: Double) {
        curve { $0.addArc(center: CGPoint(x: x, y: y), radius: r, startAngle: from, endAngle: to, clockwise: false) }
    }
    mutating func brackets(_ r: Double) { for side in [0, Double.pi] { arc(0, 0, r, side - 0.72, side + 0.72) } }
    mutating func bang(top: Double, bottom: Double, width: Double = 1.7) {
        line([(0, top), (0, bottom + (top - bottom) * 0.38)], width)
        disc(0, bottom, width * 0.56)
    }
    /// Reflector of a lamp. `side` is where the bowl points.
    mutating func dome(at x: Double, _ side: Double, width: Double = 8.6, height: Double = 7) {
        curve { p in
            p.move(to: CGPoint(x: x, y: height))
            p.addCurve(to: CGPoint(x: x, y: -height), control1: CGPoint(x: x + side * width * 1.32, y: height * 0.9),
                       control2: CGPoint(x: x + side * width * 1.32, y: -height * 0.9))
            p.closeSubpath()
        }
    }
    mutating func wave(x: Double) {
        line((0...40).map { step in
            let t = Double(step) / 40
            return (x + 1.1 * sin(t * 4 * .pi), 8 - 16 * t)
        })
    }
    mutating func ripple(from: Double, to: Double, y: Double) {
        let count = 40
        line((0...count).map { step in
            let x = from + (to - from) * Double(step) / Double(count)
            return (x, y + 0.8 * sin(x * 1.37))
        })
    }
    mutating func drop(x: Double, y: Double) {
        let shape = CGMutablePath()
        shape.move(to: CGPoint(x: x, y: y + 2.4))
        shape.addQuadCurve(to: CGPoint(x: x - 1.15, y: y - 0.6), control: CGPoint(x: x - 1.15, y: y + 0.4))
        shape.addArc(center: CGPoint(x: x, y: y - 0.6), radius: 1.15, startAngle: .pi, endAngle: 0, clockwise: false)
        shape.addQuadCurve(to: CGPoint(x: x, y: y + 2.4), control: CGPoint(x: x + 1.15, y: y + 0.4))
        add(shape)
    }
    mutating func text(_ string: String, height: Double, width: Double) {
        let glyphs = ClusterSymbols.text(string, font: CTFontCreateWithName("HelveticaNeue-Bold" as CFString, 10, nil))
        let box = glyphs.boundingBoxOfPath
        var fit = CGAffineTransform(scaleX: width / box.width, y: height / box.height).translatedBy(x: -box.midX, y: -box.midY)
        add(glyphs.copy(using: &fit)!)
    }
}
