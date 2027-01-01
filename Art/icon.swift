import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
for n in [16, 32, 128, 256, 512] {
    for k in 1...2 {
        let w = n * k
        let image = NSImage(size: NSSize(width: w, height: w))
        image.lockFocus()
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x: Double(w) / 1024, y: Double(w) / 1024)
        let face = NSBezierPath(
            roundedRect: NSRect(x: 90, y: 90, width: 844, height: 844), xRadius: 192, yRadius: 192)
        NSGradient(
            starting: NSColor(calibratedRed: 0.11, green: 0.25, blue: 0.42, alpha: 1),
            ending: NSColor(calibratedWhite: 0.045, alpha: 1))!.draw(in: face, angle: -75)
        ctx.setLineCap(.round)
        for i in 0...24 {
            let a = Double(210 - i * 10) * .pi / 180
            let r = i % 3 == 0 ? 216.0 : 263.0
            ctx.setLineWidth(i % 3 == 0 ? 25 : 12)
            ctx.setStrokeColor((i > 19 ? NSColor.systemOrange : NSColor.white).cgColor)
            ctx.move(to: CGPoint(x: 512 + r * cos(a), y: 476 + r * sin(a)))
            ctx.addLine(to: CGPoint(x: 512 + 302 * cos(a), y: 476 + 302 * sin(a)))
            ctx.strokePath()
        }
        ctx.setStrokeColor(NSColor.systemCyan.cgColor)
        ctx.setLineWidth(46)
        ctx.move(to: CGPoint(x: 457, y: 416))
        ctx.addLine(to: CGPoint(x: 695, y: 640))
        ctx.strokePath()
        NSColor.systemCyan.setFill()
        NSBezierPath(ovalIn: NSRect(x: 452, y: 416, width: 120, height: 120)).fill()
        image.unlockFocus()
        let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
        try bitmap.representation(using: .png, properties: [:])!.write(
            to: out.appending(path: "icon_\(n)x\(n)\(k==2 ? "@2x":"").png"))
    }
}
func chunk(_ code: String, _ data: Data) -> Data {
    var size = UInt32(data.count + 8).bigEndian
    return Data(code.utf8) + withUnsafeBytes(of: &size) { Data($0) } + data
}
var icons = Data()
for (code, file) in [
    ("icp4", "16x16"), ("icp5", "32x32"), ("icp6", "32x32@2x"), ("ic07", "128x128"), ("ic08", "256x256"),
    ("ic09", "512x512"), ("ic10", "512x512@2x"),
] {
    icons.append(chunk(code, try Data(contentsOf: out.appending(path: "icon_" + file + ".png"))))
}
try chunk("icns", icons).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
