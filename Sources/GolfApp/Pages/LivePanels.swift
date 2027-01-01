import GolfCore
import SwiftUI

/// Sizes follow the window from 1080 × 700 to a 27 inch screen.
struct LiveMetrics: Equatable {
    let size: CGSize
    var u: Double { min(size.width / 1_296, size.height / 694) }
    var side: Double { min(size.height * 0.72, size.width * 0.385) }
    var gap: Double { 18 * u }
    var tiles: Double { min(118 * u, size.height - side - gap) }
    /// Dials and tiles centred as one block.
    var top: Double { max(0, (size.height - side - gap - tiles) / 2) }
    func pt(_ value: Double) -> Double { max(11, value * u) }
}

struct LiveSurface: ViewModifier {
    var tint = Theme.glow
    var on = false
    var radius = 14.0
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                shape.fill(LinearGradient(colors: [Color(hex: 0x161A3C), Color(hex: 0x0A0C20)], startPoint: .top, endPoint: .bottom))
                shape.fill(LinearGradient(colors: [tint.opacity(on ? 0.26 : 0.07), .clear], startPoint: .bottomLeading, endPoint: .topTrailing))
            }
            .overlay { shape.strokeBorder(LinearGradient(colors: [on ? tint : .white.opacity(0.18), on ? tint.opacity(0.35) : .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: on ? 1.5 : 1) }
    }
}

/// Lit segments with the lowest and highest values of the trip.
struct LiveBar: View {
    let signal: DriveSignal
    let value: Double?
    let extremes: ClosedRange<Double>?
    let diesel: Bool
    let height: Double
    @Environment(\.accessibilityReduceMotion) private var still

    private var colors: [Color] {
        switch signal {
        case .coolant: [Color(hex: 0x3F7BFF), Color(hex: 0x5AC8FF), Color(hex: 0x8BE58F), Theme.needle]
        case .pressure: [Color(hex: 0xFFC24B), Color(hex: 0xFF7A4D), Theme.needle]
        case .load: [Color(hex: 0x7F7BFF), Color(hex: 0xC08BFF), Color(hex: 0xFF7AC2)]
        default: [signal.tint.opacity(0.6), signal.tint]
        }
    }
    var body: some View {
        GeometryReader { frame in
            let width = frame.size.width
            let share = value.map { signal.share($0, diesel: diesel) } ?? 0
            ZStack(alignment: .leading) {
                LiveSegments().fill(.white.opacity(0.10))
                LiveSegments(share: share).fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                if let extremes, extremes.lowerBound < extremes.upperBound {
                    ForEach([extremes.lowerBound, extremes.upperBound], id: \.self) { edge in
                        Capsule().fill(.white).frame(width: 2.5, height: height + 6)
                            .offset(x: min(width - 2.5, max(0, width * signal.share(edge, diesel: diesel) - 1.25)))
                    }
                }
            }.animation(still ? nil : .easeOut(duration: 0.35), value: value)
        }.frame(height: height)
    }
}

private struct LiveSegments: Shape {
    var share = 1.0
    var animatableData: Double {
        get { share }
        set { share = newValue }
    }
    func path(in rect: CGRect) -> Path {
        let count = max(12, Int(rect.width / 9)), pitch = rect.width / Double(count)
        return Path { path in
            for index in 0..<count {
                let left = Double(index) * pitch, width = min(pitch * 0.72, rect.width * share - left)
                if width > 0 { path.addRect(CGRect(x: rect.minX + left, y: rect.minY, width: width, height: rect.height)) }
            }
        }
    }
}

/// One measurement. The tall version adds the extremes in figures.
struct LiveCard: View {
    let signal: DriveSignal
    let sample: DriveSample?
    let extremes: ClosedRange<Double>?
    let diesel: Bool
    let m: LiveMetrics
    var tall = false
    var on = false
    var stale = false
    @Environment(\.accessibilityReduceMotion) private var still
    private var value: Double? { sample?[signal] }
    private var warm: Bool { signal == .coolant && (value ?? 0) > 105 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6 * m.u) {
                Image(systemName: signal.symbol).foregroundStyle(signal.tint).accessibilityHidden(true)
                Text(signal.brief(diesel: diesel)).foregroundStyle(Color(hex: 0xB9C2FF))
                Spacer(minLength: 0)
            }.font(.system(size: m.pt(tall ? 15 : 13), weight: .semibold)).lineLimit(1)
            Spacer(minLength: 2)
            HStack(alignment: .firstTextBaseline, spacing: 4 * m.u) {
                Text(signal.text(value)).font(.figure((tall ? 50 : 34) * m.u)).monospacedDigit().foregroundStyle(warm ? Color(hex: 0xFF8A7D) : .white)
                Text(signal.shownUnit).font(.system(size: m.pt(13), weight: .medium)).foregroundStyle(Theme.glow)
            }.lineLimit(1).opacity(stale ? 0.4 : 1)
            if tall, sample != nil, value == nil {
                Text("Non fourni par ce moteur").font(.system(size: m.pt(12))).foregroundStyle(Theme.glow)
            }
            Spacer(minLength: 2)
            LiveBar(signal: signal, value: value, extremes: extremes, diesel: diesel, height: (tall ? 14 : 8) * m.u).opacity(stale ? 0.4 : 1)
            if tall {
                HStack {
                    Text("min " + signal.text(extremes?.lowerBound))
                    Spacer()
                    Text("max " + signal.text(extremes?.upperBound))
                }.font(.figure(m.pt(15))).monospacedDigit().foregroundStyle(Color(hex: 0xB9C2FF)).padding(.top, 12 * m.u)
            }
        }
        .padding(.horizontal, (tall ? 18 : 14) * m.u).padding(.vertical, (tall ? 16 : 12) * m.u)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .modifier(LiveSurface(tint: warm ? Theme.needle : signal.tint, on: on || warm, radius: 14 * m.u))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore).accessibilityLabel(signal.title)
        .accessibilityValue(value == nil ? "aucune mesure" : signal.text(value) + " " + signal.shownUnit + (tall ? ", minimum " + signal.text(extremes?.lowerBound) + ", maximum " + signal.text(extremes?.upperBound) : ""))
    }
}

/// Curve of the last readings. A silence leaves a hole.
struct LiveCurve: View {
    struct Line: Equatable { let value: Double, label: String }
    let points: [(second: Double, value: Double)]
    let span: ClosedRange<Double>
    let range: ClosedRange<Double>
    var lines = [Line]()
    /// Moments to underline, such as a start and a finish.
    var stops = [Double]()
    let color: Color
    let font: Double

    var body: some View {
        Canvas { context, size in
            func place(_ second: Double, _ value: Double) -> CGPoint {
                CGPoint(x: (second - span.lowerBound) / (span.upperBound - span.lowerBound) * size.width,
                        y: size.height - 4 - (value - range.lowerBound) / (range.upperBound - range.lowerBound) * (size.height - 8))
            }
            for line in lines {
                let y = place(0, line.value).y
                context.stroke(Path { $0.move(to: CGPoint(x: 0, y: y)); $0.addLine(to: CGPoint(x: size.width, y: y)) }, with: .color(color.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                context.draw(Text(line.label).font(.figure(font)).foregroundStyle(color), at: CGPoint(x: 0, y: y - 2), anchor: y < font + 4 ? .topLeading : .bottomLeading)
            }
            for stop in stops {
                let x = place(stop, 0).x
                context.stroke(Path { $0.move(to: CGPoint(x: x, y: 0)); $0.addLine(to: CGPoint(x: x, y: size.height)) }, with: .color(.white.opacity(0.35)), lineWidth: 1)
            }
            var stroke = Path(), fill = Path(), previous: CGPoint?, moment = 0.0
            for point in points {
                let spot = place(point.second, point.value)
                if let last = previous, point.second - moment <= 3 {
                    stroke.addLine(to: spot)
                    fill.addLines([CGPoint(x: last.x, y: size.height), last, spot, CGPoint(x: spot.x, y: size.height)])
                    fill.closeSubpath()
                } else { stroke.move(to: spot) }
                previous = spot
                moment = point.second
            }
            context.fill(fill, with: .linearGradient(Gradient(colors: [color.opacity(0.42), color.opacity(0.02)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            for (width, opacity) in [(9.0, 0.12), (5.5, 0.22), (2.5, 1)] {
                context.stroke(stroke, with: .color(color.opacity(opacity)), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            if points.count > 1, let previous { context.fill(Path(ellipseIn: CGRect(x: previous.x - 4, y: previous.y - 4, width: 8, height: 8)), with: .color(.white)) }
        }.accessibilityHidden(true)
    }
}

/// The red screen between the dials of the Golf IV.
struct LiveScreen: View {
    let run: DriveRun?
    let model: LiveModel
    let diesel: Bool
    let m: LiveMetrics
    private let ink = Color(hex: 0xFF6A4A)
    private var signal: DriveSignal { model.chosen }

    var body: some View {
        let samples = run?.samples ?? []
        let last = samples.last
        VStack(alignment: .leading, spacing: 10 * m.u) {
            VStack(alignment: .leading, spacing: 0) {
                Text(signal == .pressure && diesel ? "Pression de turbo" : signal.title).font(.system(size: m.pt(14), weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                HStack(alignment: .firstTextBaseline, spacing: 5 * m.u) {
                    Text(signal.text(last?[signal])).font(.figure(54 * m.u)).monospacedDigit()
                    Text(signal.shownUnit).font(.figure(m.pt(18)))
                }
            }
            curve(samples).frame(maxHeight: .infinity)
            Rectangle().fill(ink.opacity(0.3)).frame(height: 1)
            HStack {
                figure("Distance", model.trip.kilometres.formatted(.number.precision(.fractionLength(1)).locale(fr)), "km")
                Spacer(minLength: 0)
                figure("Moyenne", model.trip.mean.map { "\(Int($0.rounded()))" } ?? "–", "km/h")
            }
        }
        .foregroundStyle(ink).padding(16 * m.u).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            let shape = RoundedRectangle(cornerRadius: 16 * m.u, style: .continuous)
            shape.fill(Color(hex: 0x180306)).shadow(color: Theme.needle.opacity(0.35), radius: 26 * m.u)
            shape.fill(RadialGradient(colors: [Color(hex: 0x4A0B0B), Color(hex: 0x180306)], center: .center, startRadius: 0, endRadius: m.side * 0.55))
            shape.fill(LinearGradient(stops: [.init(color: .white.opacity(0.09), location: 0), .init(color: .white.opacity(0.02), location: 0.38), .init(color: .clear, location: 0.39)], startPoint: .topLeading, endPoint: .bottomTrailing))
            shape.strokeBorder(LinearGradient(colors: [.black, Color(hex: 0x5C6590).opacity(0.8)], startPoint: .top, endPoint: .bottom), lineWidth: 2.5)
        }
        .opacity(model.stale ? 0.5 : 1)
        .accessibilityElement(children: .combine)
    }

    private func figure(_ title: String, _ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: m.pt(12), weight: .medium)).opacity(0.85)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.figure(24 * m.u)).monospacedDigit()
                Text(unit).font(.system(size: m.pt(11)))
            }
        }.lineLimit(1)
    }

    private func curve(_ samples: [DriveSample]) -> some View {
        let end = Double(samples.last?.second ?? 0), start = max(0, end - 90)
        let points = samples.suffix(91).compactMap { point in point[signal].map { (second: Double(point.second), value: signal.shown($0)) } }.filter { $0.second >= start }
        let low = points.map(\.value).min() ?? 0, high = points.map(\.value).max() ?? 1
        // A steady value stays a flat line.
        let floor: Double = switch signal { case .pressure: 0.2; case .rpm: 500; case .volts: 1; default: 10 }
        let room = max(floor, high - low) * 0.14, middle = (low + high) / 2, half = max(floor, high - low) / 2 + room
        let raw = { (value: Double) in signal == .pressure ? value * 100 + TripSummary.air : value }
        let lines = points.count < 2 ? [] : high - low < floor / 2 ? [LiveCurve.Line(value: middle, label: signal.text(raw(middle)))]
            : [LiveCurve.Line(value: high, label: signal.text(raw(high))), .init(value: low, label: signal.text(raw(low)))]
        return LiveCurve(points: points, span: start...max(start + 30, end + 1), range: middle - half...middle + half, lines: lines, stops: (run?.marks.keys.map(Double.init) ?? []).filter { $0 >= start }, color: ink, font: m.pt(13))
    }
}
