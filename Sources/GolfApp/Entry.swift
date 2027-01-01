import GolfCore
import SwiftUI

@main
struct GolfApplication: App {
    @NSApplicationDelegateAdaptor(WorkshopLifecycle.self) private var lifecycle
    @Environment(\.openWindow) private var openWindow
    @State private var workshop = Workshop()
    @State private var updater = Updater()

    var body: some Scene {
        Window("Golf IV", id: "garage") {
            Shell(w: workshop)
                .onAppear {
                    lifecycle.session = workshop
                    workshop.desk.reopen = { [openWindow] in openWindow(id: "garage") }
                    workshop.desk.open()
                    if ProcessInfo.processInfo.environment["GOLFIV_DATA"] == nil { TerminalCommand.install() }
                    updater.start { [workshop] in workshop.canTransfer && workshop.unit == nil && !workshop.welcome }
                    lifecycle.reopen = { [openWindow] in openWindow(id: "garage") }
                }
                .onDisappear { workshop.drive.stop() }
                .frame(minWidth: 1080, minHeight: 700)
                .preferredColorScheme(.light)
                .tint(Theme.indigo)
                .environment(\.locale, fr)
        }
        .defaultSize(width: 1360, height: 860)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Rechercher les mises à jour…") { updater.check() }.disabled(!updater.ready)
                Toggle("Vérifier automatiquement", isOn: $updater.automatic).disabled(!updater.ready)
                Toggle("Recevoir les versions bêta", isOn: $updater.betas).disabled(!updater.ready)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Réglages…") { workshop.path = [.settings] }.keyboardShortcut(",").disabled(locked)
            }
            CommandMenu("Aller") {
                Button("Accueil") { workshop.path = [] }.keyboardShortcut("0").disabled(locked)
                Divider()
                ForEach(Array(workshop.preferences.home.enumerated()), id: \.element.id) { index, item in
                    Button(item.place.title(workshop)) { workshop.path = [item.place] }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)"))).disabled(locked)
                }
                Divider()
                Button("Chercher…") { workshop.finding = true }.keyboardShortcut("k").disabled(locked)
            }
            CommandGroup(replacing: .newItem) {
                Button("Scan complet") { workshop.path = [.diagnostic, .scan] }.keyboardShortcut("r").disabled(locked)
                Button("Déclarer un problème…") { workshop.path = [.repairs, .declare(nil)] }.keyboardShortcut("n").disabled(locked)
            }
            CommandGroup(replacing: .printItem) {
                Button("Dossier de la voiture…") { workshop.path = [.service, .dossier] }.keyboardShortcut("p").disabled(locked)
            }
            CommandMenu("Voiture") {
                Button(workshop.stage.twin.night ? "Jour" : "Nuit") { workshop.stage.toggleNight() }.keyboardShortcut("l")
                Button(workshop.stage.twin.inside ? "Sortir" : "Monter à bord") { workshop.stage.board() }.keyboardShortcut("i")
                Button("Recentrer") { workshop.stage.recenter() }.keyboardShortcut("b")
                Divider()
                Button(workshop.demo ? "Quitter la démo" : "Voiture de démo") { workshop.swapDemo() }.keyboardShortcut("d").disabled(locked)
            }
            CommandGroup(replacing: .help) {
                Button("Raccourcis clavier") { workshop.path = [.settings, .shortcuts] }.keyboardShortcut("?").disabled(locked)
            }
        }
    }
    private var locked: Bool { workshop.welcome || workshop.restoring || workshop.busy || workshop.drive.recording }
}
