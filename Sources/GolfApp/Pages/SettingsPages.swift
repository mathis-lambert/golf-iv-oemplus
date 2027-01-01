import GolfCore
import SwiftUI

struct VehicleForm: View {
    @Bindable var w: Workshop
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Entry("Nom", $w.vehicle.name, hint: "Ma Golf")
            HStack {
                Text("Moteur").font(.system(size: 15, weight: .semibold))
                Spacer()
                Menu {
                    ForEach(EngineFamily.allCases, id: \.self) { family in
                        SwiftUI.Section(family.title) {
                            ForEach(Engine.range.filter { $0.family == family }) { engine in
                                Button("\(engine.code), \(engine.title) \(engine.power) ch") { w.vehicle.engine = engine.code }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text(w.vehicle.motor.map { "\($0.title) \($0.power) ch, \($0.code)" } ?? "À préciser")
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.steel)
                    }
                }.menuStyle(PlateMenu())
            }
            Text("Les trois lettres sont sur l’étiquette du coffre et du carnet d’entretien.").font(.system(size: 13)).foregroundStyle(Theme.steel)
            Choice("Portes", $w.garage.current.five, [(false, "3 portes"), (true, "5 portes")])
            Choice("Boîte", $w.vehicle.gearbox, Vehicle.Gearbox.allCases.map { ($0, $0.rawValue) })
            Amount("Année", $w.garage.current.year, 1997...2003)
        }
    }
}

struct DataPage: View {
    @Bindable var w: Workshop
    @State private var found: (url: URL, snapshot: WorkshopArchive.Snapshot)?
    /// The present data cannot be read: restoring needs a second yes.
    @State private var damaged: (url: URL, snapshot: WorkshopArchive.Snapshot, reason: String)?
    private var archive: WorkshopArchive { WorkshopArchive(directory: Archive.directory, recoveries: Archive.root.deletingLastPathComponent().appending(path: "GolfIV-Sauvegardes", directoryHint: .isDirectory)) }
    var body: some View {
        Page {
            Text("Une sauvegarde de \(w.vehicle.name) réunit la configuration, les rapports, les copies de calculateurs, les trajets et le carnet avec ses factures.")
                .font(.system(size: 14)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 2) {
                Row("Créer une sauvegarde", "Dans un dossier de ton choix", symbol: "square.and.arrow.up", chevron: false) { export() }
                Row("Restaurer une sauvegarde", "Les données actuelles sont copiées avant", symbol: "arrow.counterclockwise", chevron: false) { inspect() }
                Row("Montrer le dossier de l’app", symbol: "folder", chevron: false) { NSWorkspace.shared.open(Archive.directory) }
            }.padding(.horizontal, -12).disabled(!w.canTransfer)
            if w.restoring { ProgressView().controlSize(.small) }
        }
        .confirmationDialog("Restaurer la sauvegarde du \(found?.snapshot.created.moment ?? "") ?", isPresented: Binding(get: { found != nil }, set: { if !$0 { found = nil } }), presenting: found) { item in
            Button("Restaurer") { restore(item.url, item.snapshot) }
        } message: { item in
            Text("\(plural(item.snapshot.service.entries.count, "fiche")) d’entretien, \(plural(item.snapshot.drives, "trajet")). Les données actuelles seront copiées dans GolfIV-Sauvegardes.")
        }
        .confirmationDialog("Les données actuelles sont endommagées", isPresented: Binding(get: { damaged != nil }, set: { if !$0 { damaged = nil } }), presenting: damaged) { item in
            Button("Garder une copie brute et restaurer") { restore(item.url, item.snapshot, raw: true) }
        } message: { item in Text(item.reason + " La copie brute garde les fichiers tels quels, sans pouvoir y revenir d’un clic.") }
    }
    private func export() {
        w.flush()
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Golf-IV-" + Date.now.formatted(.iso8601.year().month().day())
        guard panel.runModal() == .OK, let url = panel.url else { return }
        work { [archive] in try archive.export(to: url, preferences: Data("{}".utf8), check: BackupContents.validate) } done: { _ in w.say("Sauvegarde créée") }
    }
    private func inspect() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        work { [archive] in try archive.inspect(url, check: BackupContents.validate) } done: { found = (url, $0) }
    }
    private func restore(_ url: URL, _ snapshot: WorkshopArchive.Snapshot, raw: Bool = false) {
        w.flush()
        work { [archive] in
            let contents = try BackupContents(snapshot.records)
            try archive.restore(from: url, approved: snapshot, localPreferences: Data("{}".utf8), check: BackupContents.validate, allowRawRecovery: raw)
            return contents
        } done: { w.reload($0); w.say("Données restaurées") } failed: { error in
            guard case WorkshopArchive.Failure.localDamage(let reason) = error else { return false }
            damaged = (url, snapshot, reason)
            return true
        }
    }
    private func work<T: Sendable>(_ job: @escaping @Sendable () throws -> T, done: @escaping (T) -> Void, failed: @escaping (any Error) -> Bool = { _ in false }) {
        w.restoring = true
        Task {
            do {
                let value = try await Task.detached(operation: job).value
                done(value)
            } catch { if !failed(error) { w.error = error.localizedDescription } }
            w.restoring = false
        }
    }
}

struct DisplayPage: View {
    @AppStorage("studioQuality") private var quality = StudioQuality.standard
    var body: some View {
        Page {
            Section("Qualité de la 3D") {
                Choice("Qualité", $quality, [(.fast, "Fluide"), (.standard, "Équilibrée"), (.detail, "Détaillée")])
                Text("Choisis Fluide sur batterie ou sur un Mac sans puce Apple.").font(.system(size: 13)).foregroundStyle(Theme.steel)
            }
            Section("Se déplacer") {
                Text("Glisse pour tourner autour de la voiture, défile pour approcher, clique une pièce pour l’actionner. Échap revient à la page précédente.")
                    .font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
            }
            Section("Crédits") {
                Text((Bundle.module.url(forResource: "Credits", withExtension: "txt").flatMap { try? String(contentsOf: $0, encoding: .utf8) }) ?? "")
                    .font(.system(size: 12)).foregroundStyle(Theme.steel).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
