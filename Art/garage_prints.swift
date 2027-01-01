import AppKit
import CoreText

// swift Art/garage_prints.swift : everything printed in the workshop, on one sheet: plan, posters, plates, dials, labels.
// The drawings of the car come from garage_lines.py. Places on the sheet are repeated in garage_set.py (PRINTS).
let side = 4096
let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
context.translateBy(x: 0, y: CGFloat(side))
context.scaleBy(x: 1, y: -1)

func ink(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
let paper = 0xEFE8D8, navy = 0x1E3A56, sage = 0x5E7065, red = 0xB3281E, amber = 0xD9952B, black = 0x17191B

func fill(_ r: CGRect, _ color: Int, _ alpha: CGFloat = 1) { context.setFillColor(ink(color, alpha)); context.fill(r) }
func line(_ points: [CGPoint], _ color: Int, _ width: CGFloat, close: Bool = false, dash: [CGFloat] = []) {
    context.saveGState()
    context.setStrokeColor(ink(color)); context.setLineWidth(width); context.setLineJoin(.round); context.setLineCap(.round); context.setLineDash(phase: 0, lengths: dash)
    context.addLines(between: points)
    if close { context.closePath() }
    context.strokePath()
    context.restoreGState()
}
/// align: 0 left, 0.5 centre, 1 right. y is the base line.
@discardableResult func text(_ string: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: Int, font: String = "DINCondensed-Bold", align: CGFloat = 0, track: CGFloat = 0, room: CGFloat = 0) -> CGFloat {
    if room > 0 {
        let wide = (string as NSString).size(withAttributes: [.font: NSFont(name: font, size: size)!]).width
        if wide > room { return text(string, x, y - (size - size * room / wide) * 0.36, size * room / wide, color, font: font, align: align, track: track) }
    }
    let run = NSAttributedString(string: string, attributes: [.font: NSFont(name: font, size: size)!, .foregroundColor: NSColor(cgColor: ink(color))!, .kern: track])
    let row = CTLineCreateWithAttributedString(run)
    let width = CGFloat(CTLineGetTypographicBounds(row, nil, nil, nil))
    context.saveGState()
    context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    context.textPosition = CGPoint(x: x - width * align, y: y)
    CTLineDraw(row, context)
    context.restoreGState()
    return width
}
func drawing(_ name: String) -> CGImage {
    let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: ".build/garage/line-\(name).png") as CFURL, nil)!
    let picture = CGImageSourceCreateImageAtIndex(source, 0, nil)!
    // white lines become a mask
    let grey = CGContext(data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    grey.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
    return grey.makeImage()!
}
func trace(_ name: String, _ r: CGRect, _ color: Int, heavy: Bool = false) {
    context.saveGState()
    context.translateBy(x: r.minX, y: r.maxY)
    context.scaleBy(x: 1, y: -1)
    context.interpolationQuality = .high
    for shift in heavy ? [CGSize(width: -0.7, height: 0), CGSize(width: 0.7, height: 0), CGSize(width: 0, height: 0.7), .zero] : [.zero] {
        context.saveGState()
        context.clip(to: CGRect(x: shift.width, y: shift.height, width: r.width, height: r.height), mask: drawing(name))
        context.setFillColor(ink(color))
        context.fill(CGRect(x: 0, y: 0, width: r.width, height: r.height))
        context.restoreGState()
    }
    context.restoreGState()
}
struct Outline: Decodable { let top: [[CGFloat]], low: [[CGFloat]] }
let outline = try JSONDecoder().decode(Outline.self, from: Data(contentsOf: URL(fileURLWithPath: ".build/garage/outline.json")))
func silhouette(_ x: CGFloat, _ ground: CGFloat, _ scale: CGFloat, _ color: Int) {
    let points = outline.top + outline.low.reversed()
    context.setFillColor(ink(color))
    context.addLines(between: points.map { CGPoint(x: x + $0[0] * scale, y: ground - $0[1] * scale) })
    context.fillPath()
}
func dimension(_ a: CGPoint, _ b: CGPoint, _ label: String, _ color: Int, size: CGFloat = 26) {
    line([a, b], color, 2)
    let flat = a.y == b.y
    for (p, s) in [(a, 1.0), (b, -1.0)] as [(CGPoint, CGFloat)] {
        line(flat ? [CGPoint(x: p.x + 13 * s, y: p.y - 6), p, CGPoint(x: p.x + 13 * s, y: p.y + 6)] : [CGPoint(x: p.x - 6, y: p.y + 13 * s), p, CGPoint(x: p.x + 6, y: p.y + 13 * s)], color, 2)
    }
    if flat { text(label, (a.x + b.x) / 2, a.y - 9, size, color, font: "DINAlternate-Bold", align: 0.5) }
    else { text(label, a.x + 12, (a.y + b.y) / 2 + 9, size, color, font: "DINAlternate-Bold") }
}

fill(CGRect(x: 0, y: 0, width: side, height: side), paper)

// MARK: plan, 2048 × 1252
do {
    fill(CGRect(x: 0, y: 0, width: 2048, height: 1252), navy)
    for k in 0...51 { line([CGPoint(x: k * 40 + 4, y: 0), CGPoint(x: k * 40 + 4, y: 1252)], 0x2A4B6B, k % 5 == 0 ? 2 : 1) }
    for k in 0...31 { line([CGPoint(x: 0, y: k * 40 + 6), CGPoint(x: 2048, y: k * 40 + 6)], 0x2A4B6B, k % 5 == 0 ? 2 : 1) }
    let white = 0xE8EEF2, m: CGFloat = 268  // pixels per metre
    line([CGPoint(x: 36, y: 36), CGPoint(x: 2012, y: 36), CGPoint(x: 2012, y: 1216), CGPoint(x: 36, y: 1216)], white, 3, close: true)
    trace("side", CGRect(x: 70, y: 110, width: 4.4 * m, height: 1.7 * m), white, heavy: true)
    trace("top", CGRect(x: 70, y: 640, width: 4.4 * m, height: 2.1 * m), white, heavy: true)
    trace("front", CGRect(x: 1370, y: 110, width: 2.1 * m, height: 1.7 * m), white, heavy: true)
    trace("rear", CGRect(x: 1370, y: 640, width: 2.1 * m, height: 1.7 * m), white, heavy: true)
    // the picture is centred on the car: 0.72 m at half height
    let ground = 110 + (0.85 + 0.72) * m
    line([CGPoint(x: 60, y: ground), CGPoint(x: 1960, y: ground)], white, 2)
    let axle = 70 + 2.2 * m
    dimension(CGPoint(x: axle - 1.2135 * m, y: ground + 52), CGPoint(x: axle + 1.2975 * m, y: ground + 52), "2 511", white)
    for z in [-1.2135, 1.2975] { line([CGPoint(x: axle + z * m, y: ground - 90), CGPoint(x: axle + z * m, y: ground + 66)], white, 1.5, dash: [18, 6, 4, 6]) }
    text("Vue de côté", 76, 88, 34, white); text("Vue de dessus", 76, 660, 34, white)
    text("Face avant", 1376, 88, 34, white); text("Face arrière", 1376, 660, 34, white)
    fill(CGRect(x: 1290, y: 1098, width: 722, height: 118), navy)
    line([CGPoint(x: 1290, y: 1216), CGPoint(x: 1290, y: 1098), CGPoint(x: 2012, y: 1098)], white, 3)
    line([CGPoint(x: 1720, y: 1098), CGPoint(x: 1720, y: 1216)], white, 2)
    text("GOLF IV", 1312, 1196, 104, white)
    text("Type 1J, cinq portes", 1740, 1146, 34, white); text("Cotes en millimètres", 1740, 1190, 34, white)
}
// MARK: posters, 900 × 1272
do {  // silhouette in the evening
    let r = CGRect(x: 2048, y: 0, width: 900, height: 1272)
    context.saveGState(); context.clip(to: r)
    fill(r, 0xE4D8BF)
    context.setFillColor(ink(red)); context.fillEllipse(in: CGRect(x: 2048 + 170, y: 200, width: 560, height: 560))
    for k in 0..<6 { fill(CGRect(x: 2048, y: CGFloat(520 + k * 44), width: 900, height: CGFloat(6 + k * 5)), 0xE4D8BF) }
    silhouette(2048 + 450, 852, 186, black)
    fill(CGRect(x: 2048 + 60, y: 852, width: 780, height: 5), black)
    text("GOLF IV", 2048 + 450, 1090, 236, black, align: 0.5)
    text("Quatrième génération, 1997 – 2003", 2048 + 450, 1158, 47, red, align: 0.5)
    context.restoreGState()
}
do {  // firing order
    let r = CGRect(x: 2960, y: 0, width: 900, height: 1272)
    fill(r, sage)
    let cream = 0xEFE8D8
    for (k, rise) in [0, 190, 190, 0].enumerated() {
        let x = CGFloat(2960 + 92 + k * 184), y = CGFloat(300 + rise)
        line([CGPoint(x: x - 6, y: 200), CGPoint(x: x - 6, y: 700)], cream, 6); line([CGPoint(x: x + 170, y: 200), CGPoint(x: x + 170, y: 700)], cream, 6)
        fill(CGRect(x: x + 8, y: y, width: 148, height: 120), cream)
        for g in 0..<3 { fill(CGRect(x: x + 8, y: y + 18 + CGFloat(g) * 20, width: 148, height: 7), sage) }
        let crank = CGPoint(x: x + 82, y: 800 + (rise == 0 ? -80 : 80))
        line([CGPoint(x: x + 82, y: y + 90), crank], cream, 26)
        context.setFillColor(ink(k == 0 ? amber : cream)); context.fillEllipse(in: CGRect(x: crank.x - 34, y: crank.y - 34, width: 68, height: 68))
    }
    text("1 · 3 · 4 · 2", 3410, 1100, 190, cream, align: 0.5)
    text("Ordre d’allumage", 3410, 1172, 58, cream, align: 0.5)
}
do {  // the motto
    let r = CGRect(x: 0, y: 1280, width: 900, height: 1272)
    fill(r, red)
    for (k, word) in ["LE", "DIMANCHE", "ON", "BRICOLE"].enumerated() {
        text(word, 60, CGFloat(1280 + 300 + k * 252), 262, paper, room: 780)
    }
    fill(CGRect(x: 60, y: 2400, width: 780, height: 10), paper)
    text("Mains propres s’abstenir", 60, 2476, 62, paper)
}
do {  // spanners and threads, DIN 934
    let x: CGFloat = 910, y: CGFloat = 1280
    fill(CGRect(x: x, y: y, width: 900, height: 1272), paper)
    text("Quelle clé ?", x + 60, y + 178, 170, black)
    for (k, row) in [("M5", "8"), ("M6", "10"), ("M8", "13"), ("M10", "17"), ("M12", "19"), ("M14", "22")].enumerated() {
        let base = y + 330 + CGFloat(k) * 150
        fill(CGRect(x: x + 60, y: base + 28, width: 780, height: 4), black)
        text(row.0, x + 60, base, 118, sage)
        let r = CGFloat(20 + k * 6)
        let hexagon = (0..<6).map { CGPoint(x: x + 440 + r * cos(CGFloat($0) * .pi / 3), y: base - 42 + r * sin(CGFloat($0) * .pi / 3)) }
        context.setFillColor(ink(black)); context.addLines(between: hexagon); context.fillPath()
        context.setFillColor(ink(paper)); context.fillEllipse(in: CGRect(x: x + 440 - r * 0.52, y: base - 42 - r * 0.52, width: r * 1.04, height: r * 1.04))
        text(row.1, x + 780, base, 118, red, align: 1); text("mm", x + 792, base, 40, red)
    }
}
// MARK: plates, 1000 × 212
for (k, word) in ["GOLF · IV", "1J · 1999", "1 · 3 · 4 · 2"].enumerated() {
    let r = CGRect(x: 1820, y: CGFloat(1280 + k * 220), width: 1000, height: 212)
    fill(r, 0xECEDEA)
    fill(CGRect(x: r.minX, y: r.minY, width: 86, height: 212), 0x23408E)
    line([CGPoint(x: r.minX + 5, y: r.minY + 5), CGPoint(x: r.maxX - 5, y: r.minY + 5), CGPoint(x: r.maxX - 5, y: r.maxY - 5), CGPoint(x: r.minX + 5, y: r.maxY - 5)], black, 7, close: true)
    text(word, r.minX + 540, r.minY + 184, 208, black, align: 0.5, track: 8)
}
// MARK: enamel sign, 1200 × 400
do {
    let r = CGRect(x: 1820, y: 1950, width: 1200, height: 400)
    fill(r, 0x2E4238)
    context.setStrokeColor(ink(paper)); context.setLineWidth(10)
    context.addPath(CGPath(roundedRect: r.insetBy(dx: 26, dy: 26), cornerWidth: 34, cornerHeight: 34, transform: nil)); context.strokePath()
    text("ATELIER", 2420, 2262, 330, paper, align: 0.5, track: 26)
}
// MARK: dials
func dial(_ c: CGPoint, _ r: CGFloat, _ ground: Int, _ mark: Int, from: CGFloat, to: CGFloat, count: Int, long: Int) {
    context.setFillColor(ink(ground)); context.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    for k in 0..<count {
        let t = from + (to - from) * CGFloat(k) / CGFloat(count - 1), big = k % long == 0
        let a = big ? r * 0.76 : r * 0.84
        line([CGPoint(x: c.x + a * cos(t), y: c.y + a * sin(t)), CGPoint(x: c.x + r * 0.92 * cos(t), y: c.y + r * 0.92 * sin(t))], mark, big ? r * 0.035 : r * 0.014)
    }
}
do {
    let c = CGPoint(x: 3150, y: 1600)
    fill(CGRect(x: 2830, y: 1280, width: 640, height: 640), paper)
    dial(c, 318, paper, black, from: -.pi / 2, to: 1.5 * .pi, count: 61, long: 5)
    for h in 1...12 { let t = CGFloat(h) * .pi / 6 - .pi / 2; text("\(h)", c.x + 200 * cos(t), c.y + 200 * sin(t) + 27, 76, black, font: "DINAlternate-Bold", align: 0.5) }
    func hand(_ t: CGFloat, _ l: CGFloat, _ w: CGFloat, _ color: Int) { line([CGPoint(x: c.x - 40 * cos(t), y: c.y - 40 * sin(t)), CGPoint(x: c.x + l * cos(t), y: c.y + l * sin(t))], color, w) }
    hand(CGFloat(10 * 30 + 4.5) * .pi / 180 - .pi / 2, 150, 22, black); hand(CGFloat(54) * .pi / 180 - .pi / 2, 240, 14, black); hand(2.2, 250, 5, red)
    let g = CGPoint(x: 3680, y: 1480)
    fill(CGRect(x: 3480, y: 1280, width: 400, height: 400), black)
    dial(g, 196, paper, black, from: 0.75 * .pi, to: 2.25 * .pi, count: 31, long: 5)
    text("bar", g.x, g.y + 110, 60, black, align: 0.5)
    line([CGPoint(x: g.x + 30, y: g.y + 30), CGPoint(x: g.x - 90, y: g.y - 90)], red, 10)
}
// MARK: front of the radio, 800 × 400
do {
    let x: CGFloat = 3040, y: CGFloat = 1950
    fill(CGRect(x: x, y: y, width: 800, height: 400), 0x3A2A1E)
    fill(CGRect(x: x + 30, y: y + 30, width: 440, height: 340), 0xB79B6A)
    for k in 0..<17 { fill(CGRect(x: x + 30, y: y + 38 + CGFloat(k) * 20, width: 440, height: 9), 0x7C6238) }
    fill(CGRect(x: x + 500, y: y + 30, width: 270, height: 130), 0xF0D9A0)
    for k in 0..<13 { fill(CGRect(x: x + 520 + CGFloat(k) * 19, y: y + 96, width: 3, height: k % 3 == 0 ? 40 : 24), black) }
    text("88", x + 516, y + 84, 40, black); text("108", x + 754, y + 84, 40, black, align: 1); text("FM", x + 635, y + 84, 40, red, align: 0.5)
    fill(CGRect(x: x + 640, y: y + 40, width: 6, height: 110), red)
}
// MARK: labels, 500 × 200
let labels: [(String, Int, Int)] = [
    ("VIS M6", paper, black), ("VIS M8", paper, black), ("ÉCROUS", paper, black), ("RONDELLES", paper, black), ("JOINTS", paper, black), ("FUSIBLES", paper, black), ("AMPOULES", paper, black), ("DURITES", paper, black),
    ("5W-40", 0xD9952B, black), ("DOT 4", 0xB3281E, paper), ("GRAISSE", 0x2E4238, paper), ("ANTIGEL", 0x35608A, paper), ("DÉGRIPPANT", 0xD9952B, black), ("FREINS", 0xB3281E, paper), ("PHARES", paper, black), ("DIVERS", paper, black),
]
for (k, label) in labels.enumerated() {
    let r = CGRect(x: CGFloat(k % 8 * 510), y: CGFloat(2600 + k / 8 * 210), width: 500, height: 200)
    fill(r, label.1)
    line([CGPoint(x: r.minX + 12, y: r.minY + 12), CGPoint(x: r.maxX - 12, y: r.minY + 12), CGPoint(x: r.maxX - 12, y: r.maxY - 12), CGPoint(x: r.minX + 12, y: r.maxY - 12)], label.2, 6, close: true)
    text(label.0, r.midX, r.minY + 156, 146, label.2, align: 0.5, room: 430)
}
let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!.cropping(to: CGRect(x: 0, y: 0, width: 4096, height: 3072))!)
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "Art/garage_prints.png"))
