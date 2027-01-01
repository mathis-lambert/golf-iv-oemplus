import SwiftUI

/// What the home page shows, and in which order.
struct LayoutPage: View {
    @Bindable var w: Workshop
    var body: some View {
        let sections = w.preferences.sections
        Page {
            Text("Mets en haut ce dont tu te sers. Une section masquée reste accessible par la recherche.")
                .font(.system(size: 14)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 2) {
                ForEach(Array(sections.enumerated()), id: \.element.id) { index, item in
                    let hidden = w.preferences.hidden.contains(item.key)
                    HStack(spacing: 10) {
                        Image(systemName: item.symbol).font(.system(size: 17)).foregroundStyle(hidden ? Theme.steel : item.place.tint(w)).frame(width: 26)
                        Text(item.place.title(w)).font(.display(26)).foregroundStyle(hidden ? Theme.steel : Theme.ink)
                        Spacer()
                        Button("Monter " + item.place.title(w), systemImage: "arrow.up") { move(index, -1) }.disabled(index == 0)
                        Button("Descendre " + item.place.title(w), systemImage: "arrow.down") { move(index, 1) }.disabled(index == sections.count - 1)
                        Button(hidden ? "Montrer" : "Masquer", systemImage: hidden ? "eye.slash" : "eye") {
                            withAnimation(Theme.motion) { if hidden { w.preferences.hidden.remove(item.key) } else { w.preferences.hidden.insert(item.key) } }
                        }.disabled(!hidden && w.preferences.home.count == 1)
                    }.buttonStyle(RoundButton()).padding(.vertical, 5)
                }
            }
            Picked("Au démarrage", $w.preferences.start, Preferences.Start.allCases.map { ($0, $0.title) })
            Switch("La caméra suit le menu", "La voiture montre la partie concernée par la ligne survolée.", isOn: $w.preferences.glance)
            Switch("Commandes sur l’accueil", "Verrouillage, feux, essuie-glaces et portes de la voiture 3D.", isOn: $w.preferences.controls)
            Switch("Scanner dès le branchement", "Quand un câble KKL arrive, l’app lit les calculateurs courants. Elle n’efface rien.", isOn: $w.preferences.scan)
        } footer: {
            Button("Revenir à l’arrangement d’origine") { withAnimation(Theme.motion) { w.preferences = original } }.buttonStyle(PlateButton(wide: true)).disabled(w.preferences == original)
        }
    }
    /// The leave given to agents is not an arrangement.
    private var original: Preferences { var fresh = Preferences(); fresh.agents = w.preferences.agents; return fresh }
    private func move(_ index: Int, _ step: Int) {
        var keys = w.preferences.sections.map(\.key)
        keys.swapAt(index, index + step)
        withAnimation(Theme.motion) { w.preferences.order = keys }
    }
}

struct ShortcutsPage: View {
    private let groups: [(String, [(String, String)])] = [
        ("Aller", [("⌘0", "Accueil"), ("⌘1 à ⌘7", "Sections, dans l’ordre de l’accueil"), ("⌘K", "Chercher une page, un réglage, un code"), ("⌘,", "Réglages"), ("Échap", "Page précédente"), ("↑ ↓ ↩", "Choisir et ouvrir une ligne de menu"), ("←", "Page précédente, dans un menu")]),
        ("Agir", [("⌘R", "Scanner la voiture"), ("⌘N", "Déclarer un problème"), ("⌘P", "Dossier PDF"), ("⌘D", "Voiture de démo, ou retour au connecteur")]),
        ("Voiture 3D", [("⌘L", "Jour ou nuit"), ("⌘I", "Monter à bord ou sortir"), ("⌘B", "Recentrer la voiture")]),
        ("Cartographie", [("Flèches", "Changer de case, avec ⇧ pour étendre"), ("+ et −", "Un pour cent de plus ou de moins"), ("⌘Z", "Annuler, ⇧⌘Z pour rétablir")]),
        ("Mesures", [("⌘← ⌘→", "Groupe précédent ou suivant"), ("Espace", "Démarrer ou arrêter une analyse"), ("M", "Poser un repère")]),
    ]
    var body: some View {
        Page {
            ForEach(groups, id: \.0) { name, keys in
                Section(name) {
                    ForEach(keys, id: \.0) { key, text in
                        HStack(spacing: 14) {
                            Text(key).font(.system(size: 13, weight: .bold)).padding(.horizontal, 9).frame(minWidth: 76, minHeight: 28).background(Theme.tray, in: RoundedRectangle(cornerRadius: 7))
                            Text(text).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
        }
    }
}
