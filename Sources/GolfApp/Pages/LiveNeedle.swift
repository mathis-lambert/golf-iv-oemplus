import AppKit
import SwiftUI

/// Everything that turns on a dial. Core Animation moves it outside the application, which stays at rest between readings.
struct LiveNeedle: NSViewRepresentable {
    struct Look: Equatable {
        /// Shares of the scale, from 0 to 1.
        var share: Double
        var zero: Double
        var low: Double?
        var high: Double?
        var color: Color
        var sweeping: Bool
        var still: Bool
        var side: Double
    }
    let look: Look

    func makeNSView(context: Context) -> LiveNeedleView { LiveNeedleView() }
    func updateNSView(_ view: LiveNeedleView, context: Context) { view.show(look) }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: LiveNeedleView, context: Context) -> CGSize? { CGSize(width: look.side, height: look.side) }
}

final class LiveNeedleView: NSView {
    private let root = CALayer(), trail = CALayer(), halo = CAGradientLayer(), arc = CAShapeLayer(), arm = CALayer()
    private let low = CAShapeLayer(), high = CAShapeLayer()
    private var look: LiveNeedle.Look?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        root.isGeometryFlipped = true
        layer?.addSublayer(root)
        for part in [trail, arc, low, high, arm] { root.addSublayer(part) }
        trail.addSublayer(halo)
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        guard let scale = window?.backingScaleFactor else { return }
        arm.rasterizationScale = scale
        for part in [arc, low, high] { part.contentsScale = scale }
    }

    func show(_ next: LiveNeedle.Look) {
        guard next != look else { return }
        let old = look
        look = next
        if old?.side != next.side { build(next.side) }
        if old?.color != next.color || old?.side != next.side { paint(NSColor(next.color).cgColor) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let animated = old != nil && old?.side == next.side && !next.still
        turn(halo, "transform.rotation.z", angle(next.share), next, animated)
        turn(arm, "transform.rotation.z", angle(next.share), next, animated)
        turn(arc, "strokeStart", min(next.zero, next.share), next, animated)
        turn(arc, "strokeEnd", max(next.zero, next.share), next, animated)
        for (mark, share, before) in [(low, next.low, old?.low), (high, next.high, old?.high)] {
            mark.opacity = share == nil ? 0 : 1
            if let share { turn(mark, "transform.rotation.z", angle(share), next, animated && before != nil) }
        }
        CATransaction.commit()
    }

    private func angle(_ share: Double) -> Double { (135 + 270 * share) * .pi / 180 }

    /// A layer gives its angle back folded into half a turn. Used as it comes, the needle would go all the way round.
    /// The start of a move is therefore brought back to the scale first.
    private func turn(_ layer: CALayer, _ key: String, _ value: Double, _ look: LiveNeedle.Look, _ animated: Bool) {
        guard places[ObjectIdentifier(layer), default: [:]][key] != value else { return }
        let first = places[ObjectIdentifier(layer)]?[key] == nil
        let start = Self.seen(layer, key)
        places[ObjectIdentifier(layer), default: [:]][key] = value
        layer.setValue(value, forKeyPath: key)
        guard animated, !first else { layer.removeAnimation(forKey: key); return }
        let motion: CABasicAnimation
        if look.sweeping {
            motion = CABasicAnimation(keyPath: key)
            motion.duration = 0.75
            motion.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        } else {
            // Settles before the next reading.
            let spring = CASpringAnimation(keyPath: key)
            spring.stiffness = 100
            spring.damping = 17
            spring.duration = 0.95
            motion = spring
        }
        motion.fromValue = start
        motion.toValue = value
        layer.add(motion, forKey: key)
    }
    private var places = [ObjectIdentifier: [String: Double]]()

    /// What is on screen at this instant. Angles run from 135° at zero to 405° at the end of the scale.
    private static func seen(_ layer: CALayer, _ key: String) -> Double {
        let value = ((layer.presentation() ?? layer).value(forKeyPath: key) as? NSNumber)?.doubleValue ?? 0
        guard key == "transform.rotation.z" else { return value }
        // The cut falls in the middle of the empty part, at the bottom of the dial.
        let turns = (value - .pi / 2) / (2 * .pi)
        return (turns - turns.rounded(.down)) * 2 * .pi + .pi / 2
    }
    /// Share of the scale under the needle at this instant, for the checks.
    var shown: Double { (Self.seen(arm, "transform.rotation.z") * 180 / .pi - 135) / 270 }

    // MARK: Drawing

    private func build(_ side: Double) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let r = side / 2, box = CGRect(x: 0, y: 0, width: side, height: side), middle = CGPoint(x: r, y: r)
        for part in [root, trail, halo, arc, low, high, arm] as [CALayer] {
            part.bounds = box
            part.position = middle
        }
        // Halo behind the needle, limited to the scale and fading towards the hub.
        halo.type = .conic
        halo.startPoint = CGPoint(x: 0.5, y: 0.5)
        halo.endPoint = CGPoint(x: 1, y: 0.5)
        halo.locations = [0, 0.76, 0.88, 1]
        let fade = CAGradientLayer(), sector = CAShapeLayer()
        fade.frame = box
        fade.type = .radial
        fade.startPoint = CGPoint(x: 0.5, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 1)
        fade.colors = [NSColor.clear.cgColor, NSColor.clear.cgColor, NSColor.black.cgColor]
        fade.locations = [0, 0.2, 0.88]
        sector.frame = box
        sector.path = Self.ring(middle, r * 0.525)
        sector.lineWidth = r * 0.75
        sector.strokeColor = NSColor.black.cgColor
        sector.fillColor = nil
        fade.mask = sector
        trail.mask = fade

        arc.path = Self.ring(middle, r * 0.925)
        arc.lineWidth = r * 0.020
        arc.lineCap = .round
        arc.fillColor = nil
        arc.shadowOffset = .zero
        arc.shadowRadius = r * 0.045
        arc.shadowOpacity = 1

        for (mark, color) in [(low, NSColor(Color(hex: 0x5AC8FF))), (high, NSColor(Color(hex: 0xFFC24B)))] {
            let path = CGMutablePath()
            path.addLines(between: [CGPoint(x: r * 1.913, y: r), CGPoint(x: r * 1.978, y: r * 0.967), CGPoint(x: r * 1.978, y: r * 1.033)])
            path.closeSubpath()
            mark.path = path
            mark.fillColor = color.cgColor
            mark.shadowColor = color.cgColor
            mark.shadowOffset = .zero
            mark.shadowRadius = r * 0.02
            mark.shadowOpacity = 0.8
        }

        arm.sublayers = nil
        func blade(_ width: Double) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: [
                CGPoint(x: r * 0.80, y: r - r * 0.020 * width), CGPoint(x: r * 1.84, y: r - r * 0.007 * width), CGPoint(x: r * 1.86, y: r),
                CGPoint(x: r * 1.84, y: r + r * 0.007 * width), CGPoint(x: r * 0.80, y: r + r * 0.020 * width),
            ])
            path.closeSubpath()
            return path
        }
        for (color, radius, opacity) in [(NSColor.black, 0.03, Float(0.8)), (NSColor(Theme.needle), 0.05, Float(1))] {
            let glow = CAShapeLayer()
            glow.frame = box
            glow.path = blade(1)
            glow.fillColor = NSColor(Theme.needle).cgColor
            glow.shadowColor = color.cgColor
            glow.shadowOffset = .zero
            glow.shadowRadius = r * radius
            glow.shadowOpacity = opacity
            arm.addSublayer(glow)
        }
        let paint = CAGradientLayer(), cut = CAShapeLayer(), shine = CAShapeLayer()
        paint.frame = box
        paint.startPoint = CGPoint(x: 0.5, y: 0.5)
        paint.endPoint = CGPoint(x: 1, y: 0.5)
        paint.colors = [0xB3140C, 0xFF3B2B, 0xFF8370].map { NSColor(Color(hex: $0)).cgColor }
        cut.frame = box
        cut.path = blade(1)
        paint.mask = cut
        shine.frame = box
        shine.path = blade(0.22)
        shine.fillColor = NSColor.white.withAlphaComponent(0.55).cgColor
        arm.addSublayer(paint)
        arm.addSublayer(shine)
        arm.shouldRasterize = true
        arm.rasterizationScale = window?.backingScaleFactor ?? 2
        for part in [arc, low, high] { part.contentsScale = window?.backingScaleFactor ?? 2 }
    }

    private func paint(_ color: CGColor) {
        halo.colors = [0, 0, 0.12, 0.55].map { color.copy(alpha: $0)! }
        arc.strokeColor = color
        arc.shadowColor = color
    }

    private static func ring(_ middle: CGPoint, _ radius: Double) -> CGPath {
        let path = CGMutablePath()
        path.addArc(center: middle, radius: radius, startAngle: 0.75 * .pi, endAngle: 2.25 * .pi, clockwise: false)
        return path
    }
}
