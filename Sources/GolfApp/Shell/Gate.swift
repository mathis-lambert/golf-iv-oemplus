import SwiftUI

/// Shift gate of a five-speed box. Each step of the first launch is a gear.
struct Gate: View, @preconcurrency Animatable {
    /// 0 is neutral.
    var gear: Double
    var animatableData: Double {
        get { gear }
        set { gear = newValue }
    }

    var body: some View {
        Canvas { context, size in
            var slot = Path()
            for column in 0..<3 {
                slot.move(to: point(Double(column), 0, size))
                slot.addLine(to: point(Double(column), column == 2 ? 0.5 : 1, size))
            }
            slot.move(to: point(0, 0.5, size))
            slot.addLine(to: point(2, 0.5, size))
            context.stroke(slot, with: .color(.white.opacity(0.35)), style: .init(lineWidth: 7, lineCap: .round, lineJoin: .round))
            for number in 1...5 {
                let end = Self.end(number), low = end.y == 1
                var place = point(end.x, end.y, size)
                place.y += low ? 15 : -15
                context.draw(
                    Text(verbatim: "\(number)").font(.figure(13)).foregroundStyle(.white.opacity(abs(gear - Double(number)) < 0.5 ? 1 : 0.6)), at: place)
            }
            let now = knob
            let centre = point(now.x, now.y, size)
            let ball = CGRect(x: centre.x - 9, y: centre.y - 9, width: 18, height: 18)
            context.fill(Path(ellipseIn: ball), with: .color(.white))
            context.fill(Path(ellipseIn: ball.insetBy(dx: 5, dy: 5)), with: .color(Theme.needle))
        }
        .frame(width: 84, height: 82).accessibilityHidden(true)
    }
    private func point(_ x: Double, _ y: Double, _ size: CGSize) -> CGPoint {
        CGPoint(x: 14 + x / 2 * (size.width - 28), y: 24 + y * (size.height - 48))
    }
    private static func end(_ gear: Int) -> CGPoint {
        gear == 0 ? CGPoint(x: 1, y: 0.5) : CGPoint(x: Double((gear - 1) / 2), y: gear % 2 == 1 ? 0 : 1)
    }
    /// Out of the slot, across neutral, into the next one.
    private var knob: CGPoint {
        let from = Int(gear.rounded(.down)), part = gear - Double(from)
        let a = Self.end(max(0, min(5, from))), b = Self.end(max(0, min(5, from + 1)))
        let stops = [a, CGPoint(x: a.x, y: 0.5), CGPoint(x: b.x, y: 0.5), b]
        let lengths = zip(stops, stops.dropFirst()).map { abs($0.x - $1.x) + abs($0.y - $1.y) }
        var left = part * lengths.reduce(0, +)
        for (index, length) in lengths.enumerated() where length > 0 {
            if left <= length {
                let t = left / length
                return CGPoint(x: stops[index].x + (stops[index + 1].x - stops[index].x) * t, y: stops[index].y + (stops[index + 1].y - stops[index].y) * t)
            }
            left -= length
        }
        return b
    }
}
