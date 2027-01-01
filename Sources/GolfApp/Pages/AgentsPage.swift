import Agent
import SwiftUI

/// What agents may do, how to call them in, and what they did.
struct AgentsPage: View {
    @Bindable var w: Workshop
    @State private var state = TerminalCommand.State.absent
    private static let brief = "Pilote mon app Golf IV avec la commande golfiv. Lis d’abord « golfiv guide », puis « golfiv status »."
    var body: some View {
        Page {
            Text("La commande golfiv donne accès à l’app depuis un terminal : réparations, pièces, lectures, voiture 3D. Claude Code et les autres agents s’en servent comme toi.")
                .font(.system(size: 14)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
            Switch("Autoriser les agents", "Ils lisent et remplissent tes dossiers. Agir sur la vraie voiture demande ton accord à chaque fois.", isOn: $w.preferences.agents)
            if w.preferences.agents {
                switch state {
                case .ready: Notice("Commande installée dans ~/.local/bin/golfiv.", .good)
                case .taken: Notice("Un autre fichier s’appelle déjà golfiv dans ~/.local/bin. L’app n’y touche pas.", .watch)
                case .absent: Notice("Range l’app dans le dossier Applications, puis relance-la : la commande s’installera.", .watch)
                case .failed(let reason): Notice("Installation impossible. " + reason, .watch)
                }
                if !w.desk.listening { Notice("Une autre fenêtre de Golf IV répond déjà aux agents.", .watch) }
                Section("À donner à ton agent") {
                    Text(Self.brief).font(.system(size: 14, weight: .medium)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        .padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Theme.tray, in: RoundedRectangle(cornerRadius: 10))
                }
                if !w.desk.log.isEmpty {
                    Section("Dernières commandes") {
                        ForEach(w.desk.log.prefix(20)) { entry in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                Image(systemName: entry.refusal == nil ? "checkmark" : "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(entry.refusal == nil ? Theme.green : Theme.red).frame(width: 14)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("golfiv " + entry.command).font(.system(size: 14, weight: .medium, design: .monospaced))
                                    if let refusal = entry.refusal { Text(refusal).font(.system(size: 13)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true) }
                                }
                                Spacer(minLength: 8)
                                Text(entry.date.formatted(date: .omitted, time: .shortened)).font(.system(size: 13)).foregroundStyle(Theme.steel)
                            }
                        }
                    }
                }
            }
        } footer: {
            Button("Copier la consigne") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(Self.brief, forType: .string)
                w.say("Consigne copiée")
            }.buttonStyle(PlateButton(.main, wide: true)).disabled(!w.preferences.agents)
        }
        .onAppear { if ProcessInfo.processInfo.environment["GOLFIV_DATA"] == nil { state = TerminalCommand.install() } }
    }
}
