import SwiftUI

/// Main and secondary actions.
struct PlateButton: ButtonStyle {
    enum Role { case main, plain, danger }
    var role = Role.plain
    var wide = false
    init(_ role: Role = .plain, wide: Bool = false) {
        self.role = role
        self.wide = wide
    }
    func makeBody(configuration: Configuration) -> some View { Face(role: role, wide: wide, configuration: configuration) }

    private struct Face: View {
        let role: Role
        let wide: Bool
        let configuration: ButtonStyleConfiguration
        @State private var over = false
        @Environment(\.accent) private var accent
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var still

        var body: some View {
            configuration.label
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
                .padding(.horizontal, 16).frame(height: 38).frame(maxWidth: wide ? .infinity : nil)
                .foregroundStyle(!enabled ? Theme.steel : role == .plain ? Theme.ink : .white)
                .background(enabled ? fill : Theme.tray, in: RoundedRectangle(cornerRadius: 8))
                .contentShape(RoundedRectangle(cornerRadius: 8))
                .scaleEffect(configuration.isPressed && !still ? 0.97 : 1)
                .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.14), value: over)
                .onHover { over = $0 && enabled }
        }
        private var fill: Color {
            switch role {
            case .main: over ? Theme.ink : accent
            case .danger: over ? Theme.red : Theme.red.opacity(0.9)
            case .plain: over ? Theme.edge : Theme.tray
            }
        }
    }
}

/// Icon alone, in a round target.
struct RoundButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }
    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        @State private var over = false
        var body: some View {
            configuration.label.labelStyle(.iconOnly).font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.ink).frame(width: 36, height: 36)
                .background(over ? Theme.edge : Theme.tray, in: Circle())
                .contentShape(Circle()).scaleEffect(configuration.isPressed ? 0.94 : 1)
                .animation(.easeOut(duration: 0.14), value: over)
                .onHover { over = $0 }
        }
    }
}

/// A line that opens something. The chevron moves, the line lights up.
struct Row<Trailing: View>: View {
    let title: String
    var detail: String?
    var symbol: String?
    var tint = Theme.ink
    var chevron = true
    /// Chosen with the keyboard.
    var lit = false
    var hover: (Bool) -> Void = { _ in }
    let action: () -> Void
    @ViewBuilder var trailing: Trailing
    @Environment(\.accent) private var accent
    @State private var under = false
    private var over: Bool { under || lit }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(tint)
                        .frame(width: 28)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                    if let detail {
                        Text(detail).font(.system(size: 13)).foregroundStyle(Theme.steel)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }.multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                trailing.font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.steel)
                if chevron {
                    Image(systemName: "chevron.right").font(.system(size: 12, weight: .bold))
                        .foregroundStyle(over ? accent : Theme.steel).offset(x: over ? 4 : 0)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 12).frame(minHeight: 52)
            .background(over ? accent.opacity(0.11) : .clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.16), value: over)
        .onHover { under = $0; hover($0) }
    }
}
extension Row where Trailing == EmptyView {
    init(
        _ title: String, _ detail: String? = nil, symbol: String? = nil, tint: Color = Theme.ink, chevron: Bool = true,
        lit: Bool = false, hover: @escaping (Bool) -> Void = { _ in }, action: @escaping () -> Void
    ) {
        self.init(
            title: title, detail: detail, symbol: symbol, tint: tint, chevron: chevron, lit: lit, hover: hover, action: action
        ) { EmptyView() }
    }
}

/// Exclusive choice. The marker slides to the new option.
struct Choice<Value: Hashable>: View {
    let label: String
    @Binding var selection: Value
    let options: [(Value, String)]
    @Environment(\.accent) private var accent
    @Namespace private var space
    init(_ label: String, _ selection: Binding<Value>, _ options: [(Value, String)]) {
        self.label = label
        _selection = selection
        self.options = options
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.0) { value, title in
                let on = value == selection
                Button {
                    withAnimation(Theme.motion) { selection = value }
                } label: {
                    Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(on ? Color.white : Theme.ink)
                        .padding(.horizontal, 6).frame(maxWidth: .infinity).frame(height: 32)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: 6).fill(accent).matchedGeometryEffect(id: "on", in: space)
                            }
                        }
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3).background(Theme.tray, in: RoundedRectangle(cornerRadius: 9))
        .accessibilityElement(children: .contain).accessibilityLabel(label)
    }
}

/// Switch with its explanation.
struct Switch: View {
    let title: String
    var detail: String?
    @Binding var isOn: Bool
    init(_ title: String, _ detail: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.detail = detail
        _isOn = isOn
    }
    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 15, weight: .semibold))
                if let detail { Text(detail).font(.system(size: 13)).foregroundStyle(Theme.steel) }
            }.frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
        .toggleStyle(LeverToggle()).padding(.vertical, 8)
    }
}

struct Amount: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var unit = ""
    @Environment(\.accent) private var accent
    init(_ title: String, _ value: Binding<Int>, _ range: ClosedRange<Int>, unit: String = "") {
        self.title = title
        _value = value
        self.range = range
        self.unit = unit
    }
    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(title).font(.system(size: 14, weight: .medium))
                Spacer()
                Text(verbatim: "\(value)\(unit)").font(.figure(17)).monospacedDigit().contentTransition(.numericText(value: Double(value)))
            }
            Slider(
                value: Binding(get: { Double(value) }, set: { value = Int($0.rounded()) }),
                in: Double(range.lowerBound)...Double(range.upperBound)
            ).tint(accent).accessibilityLabel(title).accessibilityValue("\(value)\(unit)")
        }.padding(.vertical, 4)
    }
}

struct Section<Content: View>: View {
    @Environment(\.accent) private var accent
    let title: String
    @ViewBuilder let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(title).font(.display(21)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                if let words = Glossary.words[title] {
                    Image(systemName: "questionmark.circle.fill").font(.system(size: 13)).foregroundStyle(accent).tip(title, words)
                }
            }
            content
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One thing to know before going on.
struct Notice: View {
    enum Tone { case info, watch, fault, good }
    let text: String
    var tone = Tone.info
    init(_ text: String, _ tone: Tone = .info) {
        self.text = text
        self.tone = tone
    }
    private var color: Color {
        switch tone {
        case .info: Theme.indigo
        case .watch: Theme.amber
        case .fault: Theme.red
        case .good: Theme.green
        }
    }
    private var symbol: String {
        switch tone {
        case .info: "info.circle.fill"
        case .watch: "exclamationmark.triangle.fill"
        case .fault: "xmark.octagon.fill"
        case .good: "checkmark.circle.fill"
        }
    }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color)
            Text(text).font(.system(size: 13)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12).background(color.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .combine)
    }
}

/// Text entry on a tray.
struct Entry: View {
    let title: String
    @Binding var text: String
    var hint = ""
    init(_ title: String, _ text: Binding<String>, hint: String = "") {
        self.title = title
        _text = text
        self.hint = hint
    }
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.steel)
            TextField(title, text: $text, prompt: Text(verbatim: hint).italic().foregroundStyle(Theme.steel.opacity(0.62))).textFieldStyle(.plain).font(.system(size: 15)).focused($focused)
                .padding(.horizontal, 12).frame(height: 38)
                .background(Theme.tray, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(focused ? Theme.indigo : .clear, lineWidth: 2))
                .accessibilityLabel(title)
        }
    }
}

struct Picked<Value: Hashable>: View {
    let title: String
    @Binding var value: Value
    let options: [(Value, String)]
    init(_ title: String, _ value: Binding<Value>, _ options: [(Value, String)]) {
        self.title = title
        _value = value
        self.options = options
    }
    var body: some View {
        HStack {
            Text(title).font(.system(size: 15, weight: .semibold))
            Spacer()
            Menu {
                Picker(title, selection: $value) {
                    ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
                }.pickerStyle(.inline).labelsHidden()
            } label: {
                HStack(spacing: 8) {
                    Text(options.first { $0.0 == value }?.1 ?? "À préciser")
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.steel)
                }
            }
                .menuStyle(PlateMenu()).accessibilityLabel(title)
        }.padding(.vertical, 6)
    }
}

/// A list that opens from a plate, with the same look as the buttons.
struct PlateMenu: MenuStyle {
    func makeBody(configuration: Configuration) -> some View {
        Menu(configuration).menuStyle(.button).buttonStyle(PlateButton()).menuIndicator(.hidden).fixedSize()
    }
}

/// Large enough to read from the engine bay. The knob travels with the finger.
struct LeverToggle: ToggleStyle {
    @Environment(\.accent) private var accent
    @Environment(\.accessibilityReduceMotion) private var still
    func makeBody(configuration: Configuration) -> some View {
        Button { withAnimation(still ? nil : Theme.motion) { configuration.isOn.toggle() } } label: {
            HStack(spacing: 14) {
                configuration.label
                Capsule().fill(configuration.isOn ? accent : Color(hex: 0xB9C0C3)).frame(width: 46, height: 26)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.white).padding(3).shadow(color: .black.opacity(0.2), radius: 1.5, y: 1)
                    }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(.isToggle).accessibilityValue(configuration.isOn ? "Oui" : "Non")
    }
}
