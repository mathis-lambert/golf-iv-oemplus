import SwiftUI

/// Drawn after the Golf IV cluster: blue figures, red needle, start at the lower left.
/// The face is painted once, only the needle and the arcs move.
struct LiveDial: View, Equatable {
    var value: Double?
    var range: ClosedRange<Double>
    var step: Double
    var minor = 4
    var red: Double?
    /// Where the arc starts when the scale goes below zero.
    var origin: Double?
    /// Extremes reached during the trip.
    var low: Double?
    var high: Double?
    let title: String
    let unit: String
    let digits: String
    var tint = Theme.glow
    var places = 0
    var divisor = 1.0
    var lit = true
    var sweeping = false
    var stale = false
    let side: Double
    @Environment(\.accessibilityReduceMotion) private var still

    nonisolated static func == (a: LiveDial, b: LiveDial) -> Bool {
        a.value == b.value && a.range == b.range && a.high == b.high && a.low == b.low && a.digits == b.digits && a.lit == b.lit
            && a.sweeping == b.sweeping && a.stale == b.stale && a.side == b.side && a.red == b.red && a.tint == b.tint
    }

    private var radius: Double { side / 2 }
    private func share(_ value: Double) -> Double {
        min(1, max(0, (value - range.lowerBound) / (range.upperBound - range.lowerBound)))
    }
    private var zero: Double { sweeping ? 0 : share(origin ?? range.lowerBound) }
    private var target: Double { sweeping ? 1 : lit ? share(value ?? range.lowerBound) : 0 }
    private var hot: Bool { !sweeping && !stale && lit && red.map { (value ?? 0) >= $0 } ?? false }
    var body: some View {
        ZStack {
            DialBody(side: side)
            DialFace(range: range, step: step, minor: minor, red: red, places: places, divisor: divisor, side: side)
                .equatable().opacity(lit ? 1 : 0.22)
            moving.opacity(stale ? 0.4 : 1)
            hub
            VStack(spacing: -radius * 0.02) {
                Text(sweeping || !lit ? "–" : digits).font(.figure(radius * 0.27)).monospacedDigit().foregroundStyle(hot ? Color(hex: 0xFF8A7D) : .white)
                Text(unit).font(.system(size: max(11, radius * 0.062), weight: .semibold)).foregroundStyle(tint)
            }
            // A soft light behind the figures. A shadow would be blurred again at every digit.
            .background { Ellipse().fill(EllipticalGradient(colors: [(hot ? Theme.needle : tint).opacity(lit ? 0.28 : 0), .clear])).padding(-radius * 0.12) }
            .opacity(!lit ? 0.3 : stale ? 0.4 : 1).offset(y: radius * 0.62)
            glass
        }
        .frame(width: side, height: side)
        .animation(.easeOut(duration: 0.5), value: stale)
        .animation(.easeOut(duration: 0.3), value: hot)
        .accessibilityElement(children: .ignore).accessibilityLabel(title)
        .accessibilityValue(value == nil || !lit ? "aucune mesure" : digits + " " + unit + (stale ? ", mesure ancienne" : "") + (hot ? ", zone rouge" : ""))
    }

    private var moving: some View {
        let marks = lit && !sweeping
        return LiveNeedle(look: .init(
            share: target, zero: zero, low: marks ? low.map(share) : nil, high: marks ? high.map(share) : nil,
            color: hot ? Theme.needle : tint, sweeping: sweeping, still: still, side: side)).opacity(lit ? 1 : 0.35)
    }

    private var hub: some View {
        ZStack {
            Circle().fill(RadialGradient(colors: [Color(hex: 0x30344E), Color(hex: 0x0B0C17)], center: .init(x: 0.38, y: 0.28), startRadius: 0, endRadius: radius * 0.19))
            Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.30), .black.opacity(0.6)], startPoint: .top, endPoint: .bottom), lineWidth: max(1, radius * 0.008))
            Circle().inset(by: radius * 0.055).fill(Color(hex: 0x080912))
            Circle().inset(by: radius * 0.055).strokeBorder(LinearGradient(colors: [.black, .white.opacity(0.16)], startPoint: .top, endPoint: .bottom), lineWidth: 1)
        }
        .frame(width: radius * 0.29, height: radius * 0.29).shadow(color: .black.opacity(0.8), radius: radius * 0.05, y: radius * 0.03)
    }

    private var glass: some View {
        ZStack {
            Circle().inset(by: radius * 0.045)
                .fill(LinearGradient(stops: [.init(color: .white.opacity(0.13), location: 0), .init(color: .white.opacity(0.025), location: 0.40), .init(color: .clear, location: 0.41)],
                                     startPoint: .init(x: 0.30, y: 0), endPoint: .init(x: 0.62, y: 1)))
            Circle().inset(by: radius * 0.05).trim(from: 0.56, to: 0.80)
                .stroke(LinearGradient(colors: [.clear, .white.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing), lineWidth: max(1, radius * 0.006))
        }.allowsHitTesting(false)
    }
}

/// Bezel and black face.
private struct DialBody: View {
    let side: Double
    var body: some View {
        let ring = side * 0.022
        ZStack {
            Circle().fill(AngularGradient(colors: [0x7D86AE, 0x1C2036, 0x4A5275, 0x12152A, 0x363C5C, 0x0D1020, 0x5C6590, 0x20243D, 0x7D86AE].map { Color(hex: $0) }, center: .center, angle: .degrees(-100)))
                .shadow(color: Color(hex: 0x2B3AD6).opacity(0.35), radius: side * 0.06)
                .shadow(color: .black.opacity(0.7), radius: side * 0.03, y: side * 0.02)
            Circle().strokeBorder(.white.opacity(0.22), lineWidth: 1)
            Circle().inset(by: ring * 0.62).fill(Color(hex: 0x02030A))
            Circle().inset(by: ring).fill(RadialGradient(stops: [
                .init(color: Color(hex: 0x12163A), location: 0), .init(color: Color(hex: 0x090B20), location: 0.55), .init(color: Color(hex: 0x03040C), location: 1),
            ], center: .center, startRadius: 0, endRadius: side / 2))
            // Turned metal, hardly visible.
            Circle().inset(by: ring).fill(AngularGradient(colors: [.white.opacity(0.05), .clear, .white.opacity(0.03), .clear, .white.opacity(0.05), .clear, .white.opacity(0.03), .clear, .white.opacity(0.05)], center: .center, angle: .degrees(40)))
            Circle().inset(by: side * 0.24).strokeBorder(LinearGradient(colors: [.black, .white.opacity(0.09)], startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
        }
    }
}

private struct DialFace: View, Equatable {
    let range: ClosedRange<Double>
    let step: Double
    let minor: Int
    let red: Double?
    let places: Int
    let divisor: Double
    let side: Double

    var body: some View {
        Canvas { context, _ in
            // Light bleeds around the figures, as through a printed film.
            context.drawLayer { layer in
                layer.addFilter(.blur(radius: side * 0.012))
                layer.opacity = 0.85
                draw(&layer)
            }
            draw(&context)
        }.frame(width: side, height: side)
    }

    private func draw(_ context: inout GraphicsContext) {
        let radius = side / 2
        func point(_ value: Double, _ share: Double) -> CGPoint {
            let angle = (135 + (value - range.lowerBound) / (range.upperBound - range.lowerBound) * 270) * .pi / 180
            return CGPoint(x: radius + cos(angle) * radius * share, y: radius + sin(angle) * radius * share)
        }
        let majors = Int(((range.upperBound - range.lowerBound) / step).rounded())
        if let red {
            var band = Path()
            let angle = 135 + (red - range.lowerBound) / (range.upperBound - range.lowerBound) * 270
            band.addArc(center: CGPoint(x: radius, y: radius), radius: radius * 0.875, startAngle: .degrees(angle), endAngle: .degrees(405), clockwise: false)
            context.stroke(band, with: .color(Theme.needle.opacity(0.55)), lineWidth: radius * 0.05)
        }
        for index in 0...majors * minor {
            let value = range.lowerBound + Double(index) * step / Double(minor)
            let major = index % minor == 0
            let hot = red.map { value >= $0 } ?? false
            var path = Path()
            path.move(to: point(value, 0.90))
            path.addLine(to: point(value, major ? 0.80 : 0.85))
            context.stroke(path, with: .color(hot ? Color(hex: 0xFF6A5C) : major ? Color(hex: 0xAAB4FF) : Theme.glow.opacity(0.75)), lineWidth: radius * (major ? 0.018 : 0.007))
            if major {
                let size = radius * (majors > 9 ? 0.105 : places > 0 ? 0.12 : 0.17)
                let text = (value / divisor).formatted(.number.precision(.fractionLength(places)).grouping(.never).locale(fr))
                context.draw(Text(text).font(.figure(size)).foregroundStyle(hot ? Color(hex: 0xFF6A5C) : Color(hex: 0xAAB4FF)), at: point(value, majors > 9 ? 0.665 : 0.655))
            }
        }
    }
}
