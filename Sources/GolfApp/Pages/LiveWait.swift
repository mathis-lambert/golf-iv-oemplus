import SwiftUI

/// Before leaving: where the figures come from, three things to know, one button.
struct LiveWait: View {
    @Bindable var w: Workshop
    let m: LiveMetrics
    private var ready: Bool { w.source != .none }

    var body: some View {
        VStack(spacing: 0) {
            Text(ready ? "Prêt à partir" : "Choisis ton connecteur").font(.display(64 * m.u)).accessibilityAddTraits(.isHeader)
                .shadow(color: Theme.indigo, radius: 22 * m.u)
            Text(ready ? "Le trajet s’enregistre dès le démarrage." : "Câble KKL, Carly ou ELM327 : tous donnent les instruments.")
                .font(.system(size: m.pt(16))).foregroundStyle(Color(hex: 0xB9C2FF)).multilineTextAlignment(.center).padding(.top, 2 * m.u)
            HStack(spacing: 12 * m.u) {
                source(w.connector?.kind.title ?? "Connecteur", w.connector == nil ? "À choisir" : "En service", w.connector?.kind.symbol ?? "cable.connector", on: w.connector != nil) { if w.connector == nil { w.path = [.settings, .link] } }
                source("Voiture de démo", "Trajet simulé", "car.side", on: w.demo) { w.use(.demo) }
            }.padding(.top, 24 * m.u)
            VStack(alignment: .leading, spacing: 13 * m.u) {
                tip("person.2.fill", "Un passager tient le Mac. Le conducteur regarde la route.")
                tip("key.fill", "Contact mis, moteur tournant.")
                tip("keyboard", "Touches 1, 2, 3 pour l’affichage, Espace pour un repère.")
            }.padding(.vertical, 24 * m.u)
            Button {
                if !ready { w.use(.demo) }
                w.startDrive()
            } label: {
                Label(ready ? "Démarrer" : "Rouler avec la démo", systemImage: "power").frame(maxWidth: .infinity)
            }
            .buttonStyle(LiveStart(m: m)).keyboardShortcut(.defaultAction).disabled(w.drive.busy || w.scanning)
        }.frame(width: 470 * m.u).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func source(_ title: String, _ detail: String, _ symbol: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button { action() } label: {
            HStack(spacing: 10 * m.u) {
                Image(systemName: symbol).font(.system(size: 20 * m.u)).foregroundStyle(on ? .white : Theme.glow).frame(width: 28 * m.u)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: m.pt(14), weight: .semibold))
                    Text(detail).font(.system(size: m.pt(12))).foregroundStyle(Color(hex: 0xB9C2FF))
                }.lineLimit(1)
                Spacer(minLength: 0)
            }.padding(.horizontal, 12 * m.u).frame(maxWidth: .infinity).frame(height: 62 * m.u)
                .modifier(LiveSurface(tint: Theme.glow, on: on, radius: 12 * m.u)).contentShape(Rectangle())
        }.buttonStyle(Quiet()).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func tip(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12 * m.u) {
            Image(systemName: symbol).foregroundStyle(Theme.glow).frame(width: 24 * m.u).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }.font(.system(size: m.pt(14)))
    }
}

/// Keeps « Non détecté » readable when the choice is not available.
private struct Quiet: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.opacity(configuration.isPressed ? 0.8 : 1) }
}

/// Red like the starter button.
private struct LiveStart: ButtonStyle {
    let m: LiveMetrics
    func makeBody(configuration: ButtonStyleConfiguration) -> some View { Face(m: m, configuration: configuration) }
    private struct Face: View {
        let m: LiveMetrics
        let configuration: ButtonStyleConfiguration
        @State private var over = false
        @Environment(\.isEnabled) private var enabled
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 14 * m.u, style: .continuous)
            configuration.label.font(.system(size: m.pt(19), weight: .bold)).foregroundStyle(.white).frame(height: 60 * m.u)
                .background { shape.fill(LinearGradient(colors: [Color(hex: over ? 0xF0402F : 0xDB2E20), Color(hex: 0xA3140D)], startPoint: .top, endPoint: .bottom)) }
                .overlay { shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1) }
                .shadow(color: Theme.needle.opacity(over ? 0.65 : 0.40), radius: 20 * m.u)
                .contentShape(Rectangle()).opacity(enabled ? 1 : 0.4).scaleEffect(configuration.isPressed ? 0.98 : 1)
                .animation(.easeOut(duration: 0.14), value: over).onHover { over = $0 }
        }
    }
}
