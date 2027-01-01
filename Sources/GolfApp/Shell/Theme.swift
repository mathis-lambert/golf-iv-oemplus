import SwiftUI

/// Pale workshop, dark ink. Colours other than indigo carry the meaning of dashboard lamps:
/// red stops you, amber asks for a check, green is on.
enum Theme {
    static let floor = Color(hex: 0xDADEDF)
    static let sheet = Color(hex: 0xF7F8F7)
    static let tray = Color(hex: 0xE9ECEC)
    static let edge = Color(hex: 0xCDD2D3)
    static let ink = Color(hex: 0x12161A)
    static let steel = Color(hex: 0x566069)
    /// Backlight of the Golf IV instruments.
    static let indigo = Color(hex: 0x2B3AD6)
    static let red = Color(hex: 0xC9211A)
    static let amber = Color(hex: 0xA86400)
    static let green = Color(hex: 0x14784A)
    /// Instruments at night.
    static let night = Color(hex: 0x060816)
    static let glow = Color(hex: 0x8E9BFF)
    static let needle = Color(hex: 0xFF3B2B)

    /// Warm shadow of the workshop, under the words laid on the scene.
    static let shade = Color(hex: 0x14100C)
    /// Light of the workshop behind its door.
    static let dawn = Color(hex: 0xFFD79A)

    static let motion = Animation.spring(response: 0.42, dampingFraction: 0.86)
}

extension Color {
    init(hex: Int) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

extension EnvironmentValues {
    /// Colour of the section on screen.
    @Entry var accent = Theme.indigo
}

extension Place {
    /// Each section has its colour. The garage takes the paint of the car.
    @MainActor func tint(_ w: Workshop) -> Color {
        switch self {
        case .diagnostic: Theme.indigo
        case .repairs: Color(hex: 0x9C2A20)
        case .analyses: Color(hex: 0x0A6E79)
        case .program: Color(hex: 0x7A2BBF)
        case .drive: Color(hex: 0xB3164A)
        case .garage: Theme.legible(w.garage.current.finish.rgb)
        case .service: Color(hex: 0xA8480F)
        default: Color(hex: 0x3B4650)
        }
    }
}

extension Theme {
    /// Same hue, dark enough for white text.
    static func legible(_ rgb: Int) -> Color {
        var parts = [16, 8, 0].map { Double(rgb >> $0 & 255) / 255 }
        func light(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        while 0.2126 * light(parts[0]) + 0.7152 * light(parts[1]) + 0.0722 * light(parts[2]) > 0.17 { parts = parts.map { $0 * 0.95 } }
        return Color(.sRGB, red: parts[0], green: parts[1], blue: parts[2])
    }
}

/// Lines come in one after the other.
private struct Arrival: ViewModifier {
    let index: Int
    @State private var here = false
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        content.opacity(here ? 1 : 0).offset(x: here || still ? 0 : -18)
            .onAppear { withAnimation(still ? nil : Theme.motion.delay(0.05 + Double(index) * 0.045)) { here = true } }
    }
}
extension View {
    func arrives(_ index: Int) -> some View { modifier(Arrival(index: index)) }
}

extension Font {
    /// The lettering of German road signs and number plates.
    static func display(_ size: CGFloat) -> Font { .custom("DINCondensed-Bold", size: size, relativeTo: .title) }
    static func figure(_ size: CGFloat) -> Font { .custom("DINAlternate-Bold", size: size, relativeTo: .body) }
}

extension Pin.Tone {
    var color: Color {
        switch self {
        case .fault: Theme.red
        case .watch: Theme.amber
        case .good: Theme.green
        case .info: Theme.indigo
        }
    }
}

let fr = Locale(identifier: "fr_FR")

extension Int {
    var grouped: String { formatted(.number.locale(fr)) }
    var km: String { grouped + " km" }
}
extension Decimal {
    var euros: String { formatted(.currency(code: "EUR").locale(fr)) }
}
extension Date {
    var day: String { formatted(.dateTime.day().month(.abbreviated).year().locale(fr)) }
    var moment: String { formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(fr)) }
}
func plural(_ count: Int, _ word: String) -> String { "\(count) \(word)\(count > 1 ? "s" : "")" }
