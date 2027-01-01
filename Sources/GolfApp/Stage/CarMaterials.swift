import AppKit
import GolfCore
import SceneKit

/// Paint, glass, trim and alloys of the car. Sorted once from the names given in Blender.
@MainActor final class CarMaterials {
    private(set) var front = [SCNMaterial](), rear = [SCNMaterial](), hatch = [SCNMaterial]()
    /// One material for the whole body, so a new colour is a handful of numbers.
    private let paint = SCNMaterial(), alloy = SCNMaterial(), trim = SCNMaterial()
    private var strips = [SCNGeometry](), caps = [SCNGeometry]()
    private var seen = Set<ObjectIdentifier>()
    private var last: Configuration?

    init() {
        for m in [paint, alloy] {
            m.lightingModel = .physicallyBased
            m.clearCoat.contents = 1.0
            m.clearCoatRoughness.contents = 0.025
            m.shaderModifiers = [.surface: MaterialShaders.paint]
        }
        (paint.name, alloy.name, trim.name) = ("Paint", "Alloy", "Trim")
        alloy.clearCoat.contents = 0.6
        alloy.clearCoatRoughness.contents = 0.09
        Recipe.plastic(0.115).apply(to: trim)
    }

    func register(_ node: SCNNode, name: String, tag: String) {
        guard let geometry = node.geometry, !name.hasPrefix("Cabin_") else { return }
        if tag.hasSuffix("Strip") || name.hasPrefix("Street_Protector") {
            strips.append(geometry)
            return
        }
        if geometry.materials.contains(where: { $0.name == "MirrorCap" }) {
            caps.append(geometry)
            return
        }
        if let glass = geometry.firstMaterial, glass.name == "Glass" || glass.name == "GlassTinted" {
            // Each opening has its own tint.
            let pane = glass.copy() as! SCNMaterial
            CabinRig.glazing(pane, alpha: 0.16)
            geometry.firstMaterial = pane
            if name.hasPrefix("WindscreenRear") { hatch.append(pane) }
            if name.contains("_WindowsFront") { front.append(pane) }
            if name.contains("_WindowsRear") { rear.append(pane) }
            return
        }
        geometry.materials = geometry.materials.map { m in
            let id = m.name ?? ""
            if id.hasPrefix("Paint") { return paint }
            if id == "Satin" { return alloy }
            if seen.insert(ObjectIdentifier(m)).inserted { Recipe.named(id)?.apply(to: m) }
            return m
        }
    }

    func apply(_ config: Configuration) {
        guard config != last else { return }
        for (panes, alpha) in [
            (front, config.glazing.front), (rear, config.glazing.rear), (hatch, config.glazing.hatch),
        ] {
            for pane in panes { pane.transparency = CGFloat(alpha) / 100 }
        }
        if last?.paintedTrim != config.paintedTrim || last == nil {
            for strip in strips { strip.materials = strip.materials.map { _ in config.paintedTrim == true ? paint : trim } }
        }
        if last?.blackCaps != config.blackCaps {
            for cap in caps { cap.materials = cap.materials.map { _ in config.blackCaps ? trim : paint } }
        }
        if last?.color != config.color { spray(config.finish, over: last?.finish) }
        if last?.rimTone != config.rimTone || last == nil {
            let tones: [(Int, Int, Double)] = [(0xC9CCCF, 0x9A9EA3, 0.16), (0x55595E, 0x2C2F33, 0.22), (0x97693F, 0x5C3B22, 0.22)]
            let tone = tones[min(max(config.rimTone ?? 0, 0), 2)]
            load(alloy, face: linear(tone.0, tone.2), flop: linear(tone.1, 0.9))
        }
        last = config
    }

    /// The new colour runs from the nose to the tail.
    private func spray(_ finish: Finish, over past: Finish?) {
        load(paint, face: linear(finish.rgb, finish.surface.flakes), flop: linear(finish.flop, finish.surface.metalness), past: past)
        paint.removeAnimation(forKey: "sweep")
        guard past != nil, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let sweep = CABasicAnimation(keyPath: "front")
        sweep.fromValue = 2.3
        sweep.toValue = -2.3
        sweep.duration = 0.8
        sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        paint.addAnimation(sweep, forKey: "sweep")
    }

    private func load(_ m: SCNMaterial, face: SCNVector4, flop: SCNVector4, past: Finish? = nil) {
        m.setValue(NSValue(scnVector4: face), forKey: "face")
        m.setValue(NSValue(scnVector4: flop), forKey: "flop")
        let old = past.map { (linear($0.rgb, $0.surface.flakes), linear($0.flop, $0.surface.metalness)) } ?? (face, flop)
        m.setValue(NSValue(scnVector4: old.0), forKey: "pastFace")
        m.setValue(NSValue(scnVector4: old.1), forKey: "pastFlop")
        m.setValue(Float(-100), forKey: "front")
    }

    private func linear(_ rgb: Int, _ w: Double) -> SCNVector4 { NSColor(rgb: rgb).linear(w) }
}

extension Finish {
    var tint: NSColor { NSColor(rgb: rgb) }
}

extension NSColor {
    convenience init(rgb: Int) {
        self.init(
            srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
}
