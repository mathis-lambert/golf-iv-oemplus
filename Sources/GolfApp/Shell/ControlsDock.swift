import GolfCore
import SwiftUI

/// Round buttons over the car. The one under the pointer grows and gives its name.
struct ControlsDock: View {
    @Bindable var w: Workshop
    @Environment(\.accessibilityReduceMotion) private var still

    private struct Key: Identifiable {
        let id: String, title: String, symbol: String
        var lit = false
        /// Room before the first button of a group.
        var gap = false
        let action: @MainActor () -> Void
    }
    private var keys: [Key] {
        let stage = w.stage
        var list = [Key]()
        if w.path.isEmpty, !w.welcome, w.preferences.controls {
            list = Control.home.map { control in Key(id: control.rawValue, title: control.title(stage), symbol: control.symbol(stage), lit: control.on(stage)) { stage.toggle(control) } }
            list.append(Key(id: "real", title: "Tester ma vraie Golf", symbol: "cable.connector") { w.path = [.diagnostic, .controls] })
        }
        if stage.moved { list.append(Key(id: "center", title: "Recentrer", symbol: "viewfinder", gap: true) { stage.recenter() }) }
        list.append(Key(id: "board", title: stage.twin.inside ? "Sortir" : "Monter à bord", symbol: stage.twin.inside ? "car.side" : "steeringwheel", gap: !stage.moved) { stage.board() })
        list.append(Key(id: "night", title: stage.twin.night ? "Jour" : "Nuit", symbol: stage.twin.night ? "sun.max" : "moon") { stage.toggleNight() })
        return list
    }

    var body: some View {
        let keys = keys, center = keys.firstIndex { $0.id == w.key }
        HStack(spacing: 0) {
            ForEach(Array(keys.enumerated()), id: \.element.id) { index, key in
                let near = center.map { abs($0 - index) }
                Button(action: key.action) {
                    Image(systemName: key.symbol).font(.system(size: 15, weight: .semibold)).contentTransition(.symbolEffect(.replace))
                        .foregroundStyle(key.lit ? .white : Theme.ink).frame(width: 36, height: 36)
                        .background(key.lit ? Theme.indigo : Theme.tray, in: Circle())
                        // Grows from its foot, like the icons of the Dock.
                        .scaleEffect(still ? 1 : near == 0 ? 1.36 : near == 1 ? 1.1 : 1, anchor: .bottom)
                        .frame(width: 44, height: 44, alignment: .bottom).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(key.title).accessibilityAddTraits(key.lit ? .isSelected : [])
                .onHover { inside in if inside { w.key = key.id } else if w.key == key.id { w.key = nil } }
                // The last names would leave the window if they were centred.
                .overlay(alignment: index >= keys.count - 2 ? .topTrailing : .top) {
                    if near == 0 {
                        Text(key.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).fixedSize()
                            .padding(.horizontal, 10).frame(height: 28).background(Theme.sheet, in: Capsule())
                            .offset(y: -40).allowsHitTesting(false).transition(.opacity)
                    }
                }
                .padding(.leading, key.gap && index > 0 ? 12 : 0).zIndex(near == 0 ? 1 : 0)
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.26, dampingFraction: 0.74), value: w.key).animation(Theme.motion, value: keys.map(\.id))
        .accessibilityElement(children: .contain).accessibilityLabel("Commandes de la voiture 3D")
    }
}

/// One control: lit while it is on.
struct ControlKey: View {
    let stage: StageModel
    let control: Control
    @State private var over = false
    var body: some View {
        let on = control.on(stage)
        Button { stage.toggle(control) } label: {
            VStack(spacing: 5) {
                Image(systemName: control.symbol(stage)).font(.system(size: 17, weight: .medium)).frame(height: 20).contentTransition(.symbolEffect(.replace))
                Text(control.title(stage)).font(.system(size: 11, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(on ? .white : Theme.ink).frame(width: 76, height: 54)
            .background(on ? Theme.indigo : over ? Theme.edge : .clear, in: RoundedRectangle(cornerRadius: 11)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.animation(.easeOut(duration: 0.14), value: over).animation(.easeOut(duration: 0.14), value: on)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The 3D car on one side, the real one on the other, never mixed up.
struct ControlsPage: View {
    @Bindable var w: Workshop
    private static let modules: [Module] = [.comfort, .cluster, .engine]
    var body: some View {
        Page {
            Section("Voiture 3D") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 4), spacing: 4) {
                    ForEach(Control.allCases) { ControlKey(stage: w.stage, control: $0) }
                }.padding(6).background(Theme.tray.opacity(0.6), in: RoundedRectangle(cornerRadius: 14))
            }
            Section(w.demo ? "Voiture de démo" : "Ma Golf") {
                Text("Le calculateur lance ses sorties l’une après l’autre, dans son ordre. Pour atteindre le verrouillage, il passe donc par celles d’avant. Au premier passage, l’app note ce que ta voiture sait faire.")
                    .font(.system(size: 14)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
                if w.source == .none {
                    Notice("Branche un câble KKL, ou essaie avec la voiture de démo.")
                    HStack {
                        Button("Choisir mon connecteur") { w.path = [.settings, .link] }.buttonStyle(PlateButton(wide: true))
                        Button("Voiture de démo") { w.use(.demo) }.buttonStyle(PlateButton(wide: true))
                    }
                } else if !w.can(.units) {
                    Notice("Un \(w.connector?.kind.title ?? "ELM327") ne sait pas commander les calculateurs. Il faut un câble KKL.", .watch)
                }
                ForEach(Self.modules) { module in
                    let known = w.knownOutputs(of: module)
                    VStack(alignment: .leading, spacing: 0) {
                        Row(module.title, known.isEmpty ? "Pas encore essayé" : "Toutes les sorties, une par une", symbol: module.symbol, tint: Theme.indigo) { go(module, nil) }
                        ForEach(known, id: \.self) { code in
                            Button { go(module, code) } label: {
                                HStack {
                                    Text(w.name(of: code, in: module)).font(.system(size: 14, weight: .medium))
                                    Spacer()
                                    Image(systemName: "play.fill").font(.system(size: 11)).foregroundStyle(Theme.indigo)
                                }.padding(.leading, 56).padding(.trailing, 14).frame(height: 34).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal, -12)
                }.disabled(w.source == .none || !w.can(.units))
            }
        }
    }
    private func go(_ module: Module, _ code: Int?) {
        w.aim = code
        w.path = [.diagnostic, .controls, .outputs(module)]
    }
}
