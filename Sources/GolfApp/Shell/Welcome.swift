import GolfCore
import SwiftUI

/// First launch. Five gears to describe the car, which changes while the owner answers.
struct Welcome: View {
    @Bindable var w: Workshop
    @State private var step = 0
    @State private var forward = true
    @State private var family = EngineFamily.dieselUnit
    @Environment(\.accessibilityReduceMotion) private var still

    private static let titles = ["Bienvenue", "Le moteur", "La carrosserie", "La couleur", "À bord", "La liaison"]

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.titles[step]).font(.display(44)).frame(height: 46, alignment: .bottom).id(step).transition(slide)
                        .accessibilityAddTraits(.isHeader)
                    Text(step == 0 ? "Point mort" : "\(ordinal(step)) sur 5").font(.system(size: 13, weight: .semibold)).opacity(0.8)
                }
                Spacer()
                Gate(gear: Double(step))
            }
            .foregroundStyle(.white).padding(.leading, 26).padding(.trailing, 18).frame(height: 112)
            .background(Theme.indigo)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) { page }
                    .padding(26).frame(maxWidth: .infinity, alignment: .leading)
            }.id(step).transition(slide)
            Rectangle().fill(Theme.edge).frame(height: 1)
            HStack(spacing: 10) {
                if step == 0 {
                    Button("Passer") { finish() }.buttonStyle(PlateButton())
                } else {
                    Button("Retour") { go(step - 1) }.buttonStyle(PlateButton()).keyboardShortcut(.cancelAction)
                }
                Button(step == 0 ? "Passer la première" : step == 5 ? "Entrer dans l’atelier" : "Rapport suivant") {
                    if step == 5 { finish() } else { go(step + 1) }
                }.buttonStyle(PlateButton(.main, wide: true)).keyboardShortcut(.defaultAction)
            }.padding(16)
        }
        .frame(width: 448).frame(maxHeight: 700)
        .background(Theme.sheet, in: RoundedRectangle(cornerRadius: 16)).clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.2), radius: 26, y: 10)
        .padding(.leading, 16).padding(.top, 40).padding(.bottom, 16)
        .environment(\.accent, Theme.indigo)
        .onAppear { family = w.vehicle.family; look() }
    }

    private var slide: AnyTransition {
        still ? .opacity : .asymmetric(
            insertion: .offset(x: forward ? 70 : -70).combined(with: .opacity), removal: .opacity.animation(.easeOut(duration: 0.1)))
    }
    private func ordinal(_ step: Int) -> String { step == 1 ? "1re" : "\(step)e" }

    private func go(_ next: Int) {
        forward = next > step
        withAnimation(still ? .easeOut(duration: 0.15) : .spring(response: 0.55, dampingFraction: 0.82)) { step = next }
        look()
    }
    private func look() {
        let twin = w.stage.twin
        switch step {
        case 1: w.stage.look(Shot([0, 0.72, 1.1], yaw: 0.42, pitch: 0.3, distance: 4.9))
        case 2: w.stage.look(.profile)
        case 3: w.stage.look(Place.paint.shot)
        case 4: w.stage.look(.dashboard)
        case 5: w.stage.look(.gauges)
        default: w.stage.look(.hero)
        }
        w.stage.twin.beam = step == 1 ? .low : .off
        w.stage.twin.ignition = twin.ignition
        w.stage.needles = step == 5 ? Sample(rpm: 900, speed: 0, coolant: 88) : nil
    }
    private func finish() {
        w.vehicle = w.vehicle
        w.stage.rest()
        w.welcome = false
        w.stage.look(.hero)
        w.stage.greet()
    }

    @ViewBuilder private var page: some View {
        switch step {
        case 0: intro
        case 1: engine
        case 2: bodywork
        case 3: colour
        case 4: cabin
        default: link
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("L’atelier de ta Golf IV, sur ton Mac.").font(.system(size: 17, weight: .semibold))
            ForEach(Array(Place.main.enumerated()), id: \.element.id) { index, item in
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Image(systemName: item.symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(item.place.tint(w)).frame(width: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.place.title(w)).font(.system(size: 15, weight: .bold))
                        Text(item.detail).font(.system(size: 13)).foregroundStyle(Theme.steel)
                    }
                }.arrives(index)
            }
            Text("Cinq questions règlent l’app sur ta voiture. Tout reste modifiable.")
                .font(.system(size: 13)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var engine: some View {
        VStack(alignment: .leading, spacing: 14) {
            Choice("Famille", $family, [(.dieselUnit, "TDI injecteurs-p."), (.dieselPump, "TDI, SDI pompe"), (.petrol, "Essence")])
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                ForEach(Engine.range.filter { $0.family == family }) { engine in
                    Tile(on: w.vehicle.engine == engine.code) { w.vehicle.engine = engine.code } content: {
                        HStack(alignment: .firstTextBaseline) {
                            Text(engine.code).font(.figure(22))
                            Spacer()
                            Text(verbatim: "\(engine.power) ch").font(.system(size: 13, weight: .semibold))
                        }
                        Text(engine.title).font(.system(size: 13)).opacity(0.8)
                    }
                }
            }.animation(Theme.motion, value: family)
            Notice("Les trois lettres sont sur l’étiquette du coffre, sous la moquette, et en tête du carnet d’entretien. Si tu ne sais pas, continue.")
        }
    }

    private var bodywork: some View {
        VStack(alignment: .leading, spacing: 18) {
            Entry("Son petit nom", $w.vehicle.name, hint: "Ma Golf")
            Choice("Portes", $w.garage.current.five, [(false, "3 portes"), (true, "5 portes")])
            Choice("Boucliers", $w.garage.current.sport, [(false, "D’origine"), (true, "Sport")])
            Amount("Année", $w.garage.current.year, 1997...2003)
            Section("Jantes") {
                VStack(spacing: 8) {
                    ForEach(Configuration.Rims.allCases, id: \.self) { rim in
                        Tile(on: w.garage.current.rims == rim) { w.garage.current.rims = rim } content: {
                            HStack {
                                Text(rim.name).font(.system(size: 15, weight: .semibold))
                                Spacer()
                                Text(verbatim: "\(rim.tyre(alternate: false).rim) pouces").font(.system(size: 13)).opacity(0.8)
                            }
                        }
                    }
                }
            }
        }
    }

    private var colour: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(w.garage.current.finish.name).font(.display(32)).contentTransition(.opacity)
                Text("Code \(w.garage.current.finish.id), \(w.garage.current.finish.surface.rawValue.lowercased())").font(.system(size: 14)).foregroundStyle(Theme.steel)
            }
            Swatches(w: w, finishes: Finish.range)
        }
    }

    private var cabin: some View {
        VStack(alignment: .leading, spacing: 18) {
            Section("Boîte de vitesses") { Choice("Boîte", $w.vehicle.gearbox, Vehicle.Gearbox.allCases.map { ($0, $0.rawValue) }) }
            Section("Volant") { Choice("Volant", Binding(get: { w.build.wheel == 1 ? 1 : 0 }, set: { w.garage.current.wheel = $0 }), [(0, "3 branches"), (1, "4 branches")]) }
            Section("Inserts") { Choice("Inserts", Binding(get: { w.build.decor ?? 0 }, set: { w.garage.current.decor = $0 }), [(0, "Bois"), (1, "Alu"), (2, "Noir")]) }
            Section("Climatisation") {
                Choice("Climatisation", Binding(get: { w.build.options.contains("Climatronic") }, set: {
                    w.garage.current.setOption("Climatisation manuelle", enabled: !$0)
                    w.garage.current.setOption("Climatronic", enabled: $0)
                }), [(false, "Manuelle"), (true, "Climatronic")])
            }
        }
    }

    private var link: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("L’app parle à la voiture par la prise OBD. Un câble KKL ouvre tous les calculateurs. Un Carly ou un ELM327 lit le moteur et enregistre les trajets.")
                .font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
            Tile(on: w.connector != nil) { finish(); w.path = [.settings, .link] } content: {
                Label(w.connector?.kind.title ?? "Choisir mon connecteur", systemImage: "cable.connector").font(.system(size: 15, weight: .semibold))
                Text(w.connector == nil ? "Câble KKL, Carly, ELM327 Bluetooth, USB ou Wi-Fi." : "Prêt à écouter la voiture.").font(.system(size: 13)).opacity(0.8)
            }
            Tile(on: w.source == .demo) { w.use(w.demo ? .none : .demo) } content: {
                Label("Voiture de démo", systemImage: "car").font(.system(size: 15, weight: .semibold))
                Text("Répond comme une vraie Golf, avec trois défauts à trouver.").font(.system(size: 13)).opacity(0.8)
            }
            Notice("Lire ne change rien dans la voiture. Écrire demande ton accord et crée toujours une copie avant. Les airbags ne sont jamais interrogés.", .good)
        }
    }
}

/// Large option. Fills with the colour of the section when chosen.
struct Tile<Content: View>: View {
    let on: Bool
    let action: () -> Void
    @ViewBuilder let content: Content
    @Environment(\.accent) private var accent
    @State private var over = false
    var body: some View {
        Button { withAnimation(Theme.motion) { action() } } label: {
            VStack(alignment: .leading, spacing: 3) { content }
                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, 11)
                .foregroundStyle(on ? .white : Theme.ink)
                .background(on ? accent : over ? accent.opacity(0.13) : Theme.tray, in: RoundedRectangle(cornerRadius: 10))
                .contentShape(RoundedRectangle(cornerRadius: 10))
        }.buttonStyle(.plain).onHover { over = $0 }.animation(.easeOut(duration: 0.14), value: over)
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Colour chart. The car takes the colour under the pointer.
struct Swatches: View {
    @Bindable var w: Workshop
    let finishes: [Finish]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: 10)], spacing: 12) {
            ForEach(finishes) { Swatch(w: w, item: $0) }
        }
    }
    private struct Swatch: View {
        @Bindable var w: Workshop
        let item: Finish
        @State private var over = false
        @Environment(\.accessibilityReduceMotion) private var still
        var body: some View {
            let on = item.id == w.garage.current.color
            Button { withAnimation(Theme.motion) { w.garage.current.color = item.id; w.trying = nil } } label: {
                VStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(Color(hex: item.rgb))
                        .overlay {
                            // The way each kind of paint takes the light.
                            LinearGradient(colors: item.surface == .solid ? [.white.opacity(0.22), .clear] : [.white.opacity(0.5), .clear, .black.opacity(0.28)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing).clipShape(RoundedRectangle(cornerRadius: 9))
                        }
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(.black.opacity(0.12)))
                        .frame(height: 46).padding(3)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? Theme.indigo : .clear, lineWidth: 2.5))
                        .scaleEffect(over && !still ? 1.08 : 1)
                    Text(item.id).font(.system(size: 11, weight: on ? .bold : .medium)).foregroundStyle(on ? Theme.ink : Theme.steel)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel(item.name).accessibilityAddTraits(on ? .isSelected : [])
            .onHover { inside in
                withAnimation(.easeOut(duration: 0.16)) { over = inside }
                if inside {
                    var build = w.garage.current
                    build.color = item.id
                    w.trying = build
                } else if w.trying?.color == item.id { w.trying = nil }
            }
            .tip(item.name, "Teinte \(item.surface.rawValue.lowercased()), code \(item.id), \(item.sales).")
        }
    }
}
