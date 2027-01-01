import SwiftUI

/// Card shown next to what the pointer rests on. Drawn by the shell, above everything.
@Observable @MainActor final class Tips {
    struct Fact: Equatable, Identifiable {
        let name: String
        let value: String
        var id: String { name }
        init(_ name: String, _ value: String) { self.name = name; self.value = value }
    }
    struct Tip: Equatable {
        var title: String
        var text: String
        var facts: [Fact] = []
        var frame = CGRect.zero
        var beside = false
    }
    static let shared = Tips()
    private(set) var current: Tip?
    @ObservationIgnored private var wait: Task<Void, Never>?

    func show(_ tip: Tip) {
        wait?.cancel()
        // Already reading one: the next comes at once.
        if current != nil { current = tip; return }
        wait = Task {
            try? await Task.sleep(for: .seconds(0.45))
            if !Task.isCancelled { current = tip }
        }
    }
    func hide(_ frame: CGRect? = nil) {
        wait?.cancel()
        if frame == nil || current?.frame == frame { current = nil }
    }
}

extension View {
    /// Explains a control or a word when the pointer rests on it.
    func tip(_ title: String, _ text: String, facts: [Tips.Fact] = [], beside: Bool = false) -> some View {
        modifier(TipArea(tip: .init(title: title, text: text, facts: facts, beside: beside)))
    }
}

private struct TipArea: ViewModifier {
    let tip: Tips.Tip
    @State private var frame = CGRect.zero
    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("shell")) }) { frame = $0 }
            .onHover { inside in
                var tip = tip
                tip.frame = frame
                if inside { Tips.shared.show(tip) } else { Tips.shared.hide(frame) }
            }
            .onDisappear { Tips.shared.hide(frame) }
            .accessibilityHint(tip.text)
    }
}

struct TipLayer: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var size = CGSize(width: 270, height: 80)
    var body: some View {
        GeometryReader { room in
            if let tip = Tips.shared.current {
                VStack(alignment: .leading, spacing: 6) {
                    Text(tip.title).font(.system(size: 14, weight: .bold))
                    if !tip.text.isEmpty {
                        Text(tip.text).font(.system(size: 13)).foregroundStyle(.white.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
                    }
                    if !tip.facts.isEmpty {
                        VStack(spacing: 5) {
                            ForEach(tip.facts) { fact in
                                HStack(alignment: .firstTextBaseline) {
                                    Text(fact.name).foregroundStyle(.white.opacity(0.7))
                                    Spacer(minLength: 12)
                                    Text(fact.value).fontWeight(.semibold).multilineTextAlignment(.trailing)
                                }.font(.system(size: 13))
                            }
                        }.padding(.top, 4)
                    }
                }
                .foregroundStyle(.white).padding(14).frame(width: 270, alignment: .leading)
                .background(Theme.ink, in: RoundedRectangle(cornerRadius: 12))
                .shadow(color: .black.opacity(0.25), radius: 16, y: 6)
                .onGeometryChange(for: CGSize.self, of: { $0.size }) { size = $0 }
                .offset(place(tip, in: room.size))
                .transition(still ? .opacity : .scale(scale: 0.94, anchor: .leading).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.16), value: Tips.shared.current)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
    private func place(_ tip: Tips.Tip, in room: CGSize) -> CGSize {
        let frame = tip.frame
        let right = frame.maxX + 16 + size.width < room.width - 12
        var x = frame.maxX + 16, y = frame.midY - size.height / 2
        if !tip.beside || !right {
            x = frame.midX - size.width / 2
            y = frame.minY - size.height - 10 > 12 ? frame.minY - size.height - 10 : frame.maxY + 10
        }
        return CGSize(width: min(max(12, x), room.width - size.width - 12), height: min(max(12, y), room.height - size.height - 12))
    }
}

/// Words of the trade, in one or two sentences.
enum Glossary {
    static let words: [String: String] = [
        "Déport": "L’ET est la distance entre le milieu de la jante et sa face d’appui. Plus il est petit, plus la roue sort vers l’aile.",
        "Écriture débloquée": "Un calculateur s’ouvre à l’écriture quand tu as confirmé que l’app lit bien le bon, sur ta voiture.",
        "Réglages de base": "Le calculateur lance lui-même un essai ou un apprentissage, et l’app affiche ce qu’il mesure. Il s’arrête quand tu quittes la page.",
        "Tests antipollution": "Le moteur se contrôle seul en roulant. Après un effacement ou une batterie débranchée, ces tests repartent de zéro.",
    ]
}
