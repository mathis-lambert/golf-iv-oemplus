import Charts
import GolfCore
import SwiftUI
import Tuning
import UniformTypeIdentifiers

extension SafetyFinding.Severity { var tone: Notice.Tone { self == .block ? .fault : .watch } }
/// The same finding in several blocks is said once.
struct FindingGroup: Identifiable {
    let first: SafetyFinding
    var blocks: [Int]
    var id: String { first.id }
    var place: String { first.mapTitle + (blocks.isEmpty ? "" : blocks.count == 1 ? ", bloc \(blocks[0])" : ", blocs " + blocks.map(String.init).joined(separator: ", ")) }
    static func all(_ list: [SafetyFinding]) -> [FindingGroup] {
        var groups = [FindingGroup]()
        for finding in list {
            if let index = groups.firstIndex(where: { $0.first.message == finding.message && $0.first.rule == finding.rule && $0.first.severity == finding.severity && $0.first.mapTitle == finding.mapTitle }) {
                finding.block.map { groups[index].blocks.append($0) }
            } else { groups.append(FindingGroup(first: finding, blocks: finding.block.map { [$0] } ?? [])) }
        }
        return groups.map { FindingGroup(first: $0.first, blocks: $0.blocks.sorted()) }
    }
}
extension MapCategory {
    var symbol: String {
        switch self {
        case .demand: "figure.walk"
        case .limiters: "gauge.with.dots.needle.100percent"
        case .turbo: "fan"
        case .injection: "drop"
        case .other: "square.grid.3x3"
        }
    }
}
extension Workshop {
    /// Part number of the engine control unit, as the car itself gave it.
    private var engineIdentity: (text: String, date: Date)? {
        for report in reports where report.mode != .simulation && report.check == nil {
            if let reading = report.readings.first(where: { $0.address == Module.engine.id }) { return (reading.identity, report.date) }
        }
        return nil
    }
    /// Does this file come from the control unit read in the car? Nil when the car was never read.
    func matches(_ calibration: Calibration) -> Bool? {
        guard let identity = engineIdentity, let reference = calibration.identity.reference else { return nil }
        guard let mounted = partNumber(in: identity.text), let written = partNumber(in: reference) else { return nil }
        return mounted == written
    }
}

/// Projects, and how to start one.
struct TuningPage: View {
    @Bindable var w: Workshop
    @State private var remove: Project?
    @State private var working = false
    var body: some View {
        Page {
            if w.maps.projects.isEmpty {
                Text("Pars du fichier de ta voiture").font(.display(26))
                Text("Une cartographie se modifie à partir du fichier lu dans ton propre calculateur, jamais d’un fichier trouvé ailleurs.").font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 2) {
                ForEach(w.maps.projects) { project in
                    HStack(spacing: 0) {
                        Row(project.name, [project.reference, plural(project.revisions.count, "version")].compactMap(\.self).joined(separator: ", "), symbol: "square.grid.3x3.topleft.filled") { w.open(.tune(project.id)) }
                        Button("Supprimer \(project.name)", systemImage: "trash") { remove = project }.buttonStyle(BareIcon())
                    }
                }
            }.padding(.horizontal, -12)
            Section("Comment ça se passe") {
                VStack(alignment: .leading, spacing: 12) {
                    step(1, "Lis deux fois le calculateur avec ton outil de reprogrammation : l’app exigera deux lectures identiques. Garde ce fichier en deux endroits. S’il a déjà été reprogrammé, l’app le prendra pour l’origine.")
                    step(2, "Ouvre-le ici. L’app reconnaît les cartes et vérifie les sommes de contrôle.")
                    step(3, "Modifie, contrôle, compare. L’original reste intact.")
                    step(4, "Exporte, écris avec ton outil, relis le calculateur et compare la relecture ici.")
                }
            }
            Notice("L’app ne lit et n’écrit pas la mémoire du calculateur par le câble. Une écriture interrompue peut le rendre muet : cette étape reste à un outil fait pour ça, avec un chargeur de batterie branché.")
        } footer: {
            Button("Projet d’essai") { Task { await start(SyntheticImage.make(w.vehicle.engine == "ASZ" ? .asz : .ajm), "Projet d’essai") } }.buttonStyle(PlateButton())
            Button("Ouvrir un fichier") { pick() }.buttonStyle(PlateButton(.main, wide: true)).keyboardShortcut("o")
        }
        .disabled(working)
        .modifier(MapError(w: w))
        .confirmationDialog("Supprimer \(remove?.name ?? "") ?", isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }), presenting: remove) { project in
            Button("Mettre à la corbeille", role: .destructive) { w.maps.remove(project) }
        } message: { _ in Text("Le projet, ses versions et sa copie de l’original vont dans la corbeille du Mac.") }
    }
    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: "\(number)").font(.figure(17)).foregroundStyle(Place.program.tint(w)).frame(width: 14)
            Text(text).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func pick() {
        guard let (data, url) = MapFile.pick("Choisis le fichier lu dans le calculateur") else { return }
        Task { await start(data, url.deletingPathExtension().lastPathComponent, MapFile.written(url)) }
    }
    private func start(_ data: Data, _ name: String, _ written: Date? = nil) async {
        working = true
        defer { working = false }
        if let id = await w.maps.start(data, name: name, written: written) { w.open(.tune(id)) }
    }
}

enum MapFile {
    static func written(_ url: URL) -> Date? { try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
    /// A file chosen by the owner. Anything far larger than a control unit memory is not read.
    @MainActor static func pick(_ message: String) -> (Data, URL)? {
        let panel = NSOpenPanel()
        panel.message = message
        panel.allowedContentTypes = [.data]
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return size > 8_388_608 ? (Data(count: 1), url) : (try? Data(contentsOf: url)).map { ($0, url) }
    }
}

/// Sends the errors of the maps to the alert of the window.
struct MapError: ViewModifier {
    @Bindable var w: Workshop
    func body(content: Content) -> some View {
        content.onChange(of: w.maps.error) { _, text in if let text { w.error = text; w.maps.error = nil } }
    }
}

/// Opens the project of a page, then shows it.
struct Opened<Content: View>: View {
    @Bindable var w: Workshop
    let id: UUID
    @ViewBuilder let content: (MapBench) -> Content
    var body: some View {
        Group {
            if let bench = w.maps.bench, bench.project == id { content(bench) }
            else if let failure = w.maps.failure { Page { Notice(failure, .fault) } }
            else { Page { HStack(spacing: 12) { ProgressView().controlSize(.small); Text("Lecture du fichier").font(.system(size: 14)) } } }
        }
        .task(id: id) { await w.maps.open(id) }
        .modifier(MapError(w: w))
    }
}

/// One project: what the file is, its maps, and the way to the export.
struct TunePage: View {
    @Bindable var w: Workshop
    let bench: MapBench
    @State private var naming = false
    private var id: UUID { bench.project }
    var body: some View {
        let identity = bench.original.identity
        let used = bench.original.blocks.filter(\.isUsed)
        Page {
            if identity.isDemo { Notice("Fichier fabriqué par l’app pour s’exercer. Il ne s’exporte pas.") }
            ForEach(bench.original.restrictions, id: \.self) { Notice($0, .watch) }
            if w.matches(bench.original) == false { Notice("La référence de ce fichier n’est pas celle du calculateur lu dans ta voiture. Ne l’écris pas dedans.", .fault) }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .topLeading), count: 3), alignment: .leading, spacing: 12) {
                fact("Calculateur", identity.family.title)
                fact("Référence", identity.reference ?? "Absente")
                fact("Moteur", identity.engine ?? "Non indiqué")
                fact("Logiciel", identity.softwareNumber ?? "Absent")
                fact("Matériel", identity.hardwareNumber ?? "Absent")
                fact("Sommes de contrôle", bench.original.checksum.variant == nil ? "Non reconnues" : "Justes")
            }
            VStack(spacing: 2) {
                Row("Contrôle et comparaison", review, symbol: bench.safety.allowsExport ? "checkmark.shield" : "xmark.shield") { w.open(.tuneReview(id)) }
                Row("Versions", version, symbol: "clock.arrow.circlepath") { w.open(.tuneVersions(id)) }
            }.padding(.horizontal, -12)
            if used.count > 1 {
                Choice("Bloc", Binding(get: { bench.block }, set: { w.maps.block($0) }), used.map { ($0.id, $0.title) })
                if let gearbox = used.first(where: { $0.id == bench.block })?.gearbox { Text(gearbox.title).font(.system(size: 13)).foregroundStyle(Theme.steel) }
            }
            let maps = bench.original.maps(in: bench.block)
            ForEach(MapCategory.allCases, id: \.self) { category in
                let list = maps.filter { $0.category == category }
                if !list.isEmpty {
                    Section(category.title) {
                        VStack(spacing: 2) { ForEach(list) { line($0) } }.padding(.horizontal, -12)
                    }
                }
            }
            if maps.isEmpty { Text("Aucune carte reconnue dans ce bloc.").font(.system(size: 14)) }
        } footer: {
            if w.maps.unsaved { Button("Enregistrer une version") { naming = true }.buttonStyle(PlateButton()).keyboardShortcut("s") }
            Button("Exporter") { w.open(.tuneExport(id)) }.buttonStyle(PlateButton(.main, wide: true)).disabled(!bench.original.isEditable || !bench.draft.hasChanges)
        }
        .sheet(isPresented: $naming) { VersionSheet(w: w) }
    }
    private var review: String {
        guard bench.judged else { return "Calcul en cours" }
        if !bench.draft.hasChanges { return "Rien n’est modifié" }
        let blocks = FindingGroup.all(bench.safety.blocks).count, warnings = FindingGroup.all(bench.safety.warnings).count
        return blocks + warnings == 0 ? "Rien à signaler" : [blocks > 0 ? plural(blocks, "point") + " bloquant" + (blocks > 1 ? "s" : "") : nil, warnings > 0 ? "\(warnings) à vérifier" : nil].compactMap(\.self).joined(separator: ", ")
    }
    private var version: String {
        let name = bench.base.flatMap { w.maps.project?.revision($0)?.name } ?? "Origine"
        return w.maps.unsaved ? name + ", avec des changements non enregistrés" : name
    }
    private func fact(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.system(size: 12)).foregroundStyle(Theme.steel)
            Text(value).font(.system(size: 14, weight: .semibold)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func line(_ map: CalibrationMap) -> some View {
        let count = bench.draft.changeCount(in: map), locked = bench.original.lock(of: map) != nil
        return Row(title: map.title, detail: map.purpose, symbol: locked ? "lock" : map.category.symbol, tint: count > 0 ? Theme.indigo : Theme.ink) { w.open(.tuneMap(id, map.address)) } trailing: {
            Text(count > 0 ? plural(count, "case") : "\(map.rowCount) × \(map.columnCount)").font(.system(size: 13, weight: count > 0 ? .bold : .regular)).foregroundStyle(count > 0 ? Theme.indigo : Theme.steel)
        }
    }
}

struct VersionSheet: View {
    @Bindable var w: Workshop
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var note = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Enregistrer une version").font(.display(28))
            Entry("Nom", $name, hint: "Limiteur de fumée adouci")
            Entry("Ce que tu cherches", $note, hint: "Moins de fumée sous 2 000 tr/min")
            HStack {
                Button("Annuler") { dismiss() }.buttonStyle(PlateButton()).keyboardShortcut(.cancelAction)
                Button("Enregistrer") { if w.maps.save(name.trimmingCharacters(in: .whitespaces), note: note) { w.say("Version enregistrée"); dismiss() } }
                    .buttonStyle(PlateButton(.main, wide: true)).keyboardShortcut(.defaultAction).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }.padding(24).frame(width: 440).foregroundStyle(Theme.ink).background(Theme.sheet).environment(\.accent, Place.program.tint(w))
    }
}

/// Safety rules, estimate and list of what changed.
struct ReviewPage: View {
    @Bindable var w: Workshop
    let bench: MapBench
    @State private var other: (name: String, comparison: Comparison)?
    var body: some View {
        Page {
            Section("Règles de sécurité") {
                if !bench.draft.hasChanges { Text("Le fichier est identique à l’original.").font(.system(size: 14)) }
                else if bench.judged, bench.safety.findings.isEmpty { Notice("Aucune règle n’est dépassée.", .good) }
                ForEach(FindingGroup.all(bench.safety.findings)) { group in
                    let finding = group.first
                    Button { open(finding.map, finding.cells) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Notice(finding.message, finding.severity.tone)
                            Text(finding.severity.title + ", " + group.place).font(.system(size: 12)).foregroundStyle(Theme.steel).padding(.leading, 12)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(finding.map == nil)
                }
            }
            Section("Turbo monté") {
                Picked("Modèle", Binding(get: { bench.turbo }, set: { w.maps.turbo($0) }), Turbocharger.allCases.map { ($0, $0.title) })
                Text(bench.turbo.note).font(.system(size: 13)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
            }
            if let stock = bench.stock, let power = bench.power { EstimateCard(stock: stock, power: power, changed: bench.draft.hasChanges) }
            Section("Ce qui a changé") { ChangeList(comparison: Comparison(bench.draft)) { open($0.id, []) } }
            if let other { Section("Écarts entre \(other.name) et l’original") { ChangeList(comparison: other.comparison) { open($0.id, []) } } }
        } footer: {
            Button("Comparer un autre fichier à l’original") { compare() }.buttonStyle(PlateButton(wide: true))
        }
    }
    private func open(_ address: Int?, _ cells: [MapCell]) {
        guard let address else { return }
        w.maps.focus = cells
        w.open(.tuneMap(bench.project, address))
    }
    private func compare() {
        guard let (data, url) = MapFile.pick("Choisis le fichier à comparer") else { return }
        let original = bench.original
        Task {
            do { other = (url.lastPathComponent, try await Task.detached { Comparison(original, try Calibration(data)) }.value) } catch { w.error = error.localizedDescription }
        }
    }
}

private struct ChangeList: View {
    let comparison: Comparison
    let open: (Comparison.MapChange) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(comparison.warnings, id: \.self) { Notice($0, .watch) }
            if comparison.isIdentical { Text("Aucune différence.").font(.system(size: 14)) }
            VStack(spacing: 2) {
                ForEach(comparison.maps) { change in
                    Row(title: change.map.title, detail: "Bloc \(change.map.block), " + (change.largest.map { "au plus \(change.map.scale.text($0.before)) → \(change.map.scale.text($0.after))" } ?? ""), symbol: change.map.category.symbol) { open(change) } trailing: { Text(plural(change.cells.count, "case")) }
                }
            }.padding(.horizontal, -12)
        }
    }
}

private struct EstimateCard: View {
    let stock, power: PowerEstimate
    let changed: Bool
    var body: some View {
        Section("Couple et puissance estimés") {
            HStack(spacing: 28) {
                peak("Couple", stock.peakTorque?.torque, power.peakTorque?.torque, "Nm")
                peak("Puissance", stock.peakPower?.power, power.peakPower?.power, "ch")
                Spacer()
            }
            Chart {
                if changed { lines(stock, "Origine", Theme.steel, [4, 3]) }
                lines(power, changed ? "Modifié" : "Origine", Theme.ink, [])
            }
            .chartXAxisLabel("tr/min").chartYAxisLabel("Nm, ch").chartXScale(domain: (power.points.first?.speed ?? 0)...max(power.points.last?.speed ?? 1, (power.points.first?.speed ?? 0) + 1)).frame(height: 170)
            Text(PowerEstimate.caution).font(.system(size: 13)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
        }
    }
    @ChartContentBuilder private func lines(_ estimate: PowerEstimate, _ name: String, _ color: Color, _ dash: [CGFloat]) -> some ChartContent {
        ForEach(estimate.points) { point in
            LineMark(x: .value("Régime", point.speed), y: .value("Couple", point.torque), series: .value("Courbe", "Couple " + name)).foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2.5, dash: dash))
        }
        ForEach(estimate.points) { point in
            LineMark(x: .value("Régime", point.speed), y: .value("Puissance", point.power), series: .value("Courbe", "Puissance " + name)).foregroundStyle(Color(hex: 0x7A2BBF).opacity(dash.isEmpty ? 1 : 0.5)).lineStyle(StrokeStyle(lineWidth: 2.5, dash: dash))
        }
    }
    private func peak(_ name: String, _ before: Double?, _ after: Double?, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) { RoundedRectangle(cornerRadius: 2).fill(name == "Couple" ? Theme.ink : Color(hex: 0x7A2BBF)).frame(width: 14, height: 4); Text(name).font(.system(size: 12)).foregroundStyle(Theme.steel) }
            if let before, let after {
                Text(verbatim: (changed && Int(before) != Int(after) ? "\(Int(before)) → " : "") + "\(Int(after)) " + unit).font(.figure(22))
            }
        }
    }
}

/// Every version kept, and the way back to each.
struct VersionsPage: View {
    @Bindable var w: Workshop
    let bench: MapBench
    @State private var leaving: Revision??
    @State private var remove: Revision?
    @State private var naming = false
    var body: some View {
        let list = (w.maps.project?.revisions ?? []).sorted { $0.date > $1.date }
        Page {
            if w.maps.unsaved { Notice("La table contient des changements qui ne sont dans aucune version.", .watch) }
            VStack(spacing: 2) {
                ForEach(list) { item in
                    HStack(spacing: 0) {
                        Row(title: item.name, detail: [item.date.moment, plural(item.changes.count, "case"), item.note.isEmpty ? nil : item.note].compactMap(\.self).joined(separator: ", "), symbol: bench.base == item.id ? "checkmark.circle.fill" : "circle") { take(item) } trailing: { if bench.base == item.id { Text("Sur la table") } }
                        Button("Supprimer \(item.name)", systemImage: "trash") { remove = item }.buttonStyle(BareIcon())
                    }
                }
                Row(title: "Origine", detail: "Le fichier lu, jamais modifié", symbol: bench.base == nil ? "checkmark.circle.fill" : "circle") { take(nil) } trailing: { if bench.base == nil { Text("Sur la table") } }
            }.padding(.horizontal, -12)
        } footer: {
            Button("Enregistrer une version") { naming = true }.buttonStyle(PlateButton(.main, wide: true)).disabled(!w.maps.unsaved || !bench.draft.hasChanges)
        }
        .sheet(isPresented: $naming) { VersionSheet(w: w) }
        .confirmationDialog("Abandonner les changements non enregistrés ?", isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }), presenting: leaving) { item in
            Button("Abandonner et changer de version", role: .destructive) { w.maps.take(item) }
        } message: { _ in Text("Enregistre d’abord une version si tu veux les garder.") }
        .confirmationDialog("Supprimer la version \(remove?.name ?? "") ?", isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }), presenting: remove) { item in
            Button("Supprimer", role: .destructive) { w.maps.remove(item) }
        } message: { _ in Text("Les versions faites à partir d’elle restent entières.") }
    }
    private func take(_ item: Revision?) {
        if w.maps.unsaved { leaving = .some(item) } else { w.maps.take(item) }
    }
}

/// The last door before a file leaves the app.
struct ExportPage: View {
    @Bindable var w: Workshop
    let bench: MapBench
    @State private var read = false
    @State private var naming = false
    @State private var working = false
    @State private var done: (folder: URL, export: Export)?
    @State private var proof: ReadBack?
    @State private var origin: String?
    private var demo: Bool { bench.original.identity.isDemo }
    private var foreign: Bool { w.matches(bench.original) == false }
    private var confirmed: Bool { w.maps.project?.isConfirmed(for: bench.original) == true }
    private var ready: Bool { bench.original.isEditable && confirmed && bench.draft.hasChanges && !w.maps.unsaved && bench.judged && bench.safety.allowsExport && !foreign && (read || bench.safety.warnings.isEmpty) }
    var body: some View {
        Page {
            check(bench.original.isEditable, "Fichier reconnu, sommes de contrôle d’origine justes", bench.original.restrictions.first)
            check(confirmed, demo ? "Projet d’essai, sans seconde lecture" : "Deux lectures du calculateur identiques", "Une seule lecture : les sommes de contrôle ne surveillent pas tout le programme.")
            if !confirmed {
                Text("Relis le calculateur une seconde fois avec ton outil, puis choisis ce nouveau fichier. S’ils diffèrent d’un seul octet, l’une des lectures est abîmée.").font(.system(size: 13)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
                Button("Choisir la seconde lecture") { second() }.buttonStyle(PlateButton())
            }
            check(!w.maps.unsaved && bench.base != nil, "Changements enregistrés dans une version", "Enregistre ta version : l’export part toujours d’elle.")
            check(bench.safety.allowsExport, "Aucune règle bloquante", plural(bench.safety.blocks.count, "point") + " à corriger dans Contrôle.")
            if foreign { check(false, "", "La référence du fichier n’est pas celle du calculateur lu dans ta voiture.") }
            if !demo, w.matches(bench.original) == nil { Notice("L’app n’a jamais lu le calculateur moteur de cette voiture. Elle ne peut pas vérifier que ce fichier en vient.", .watch) }
            if !bench.safety.warnings.isEmpty {
                Section("À vérifier avant d’exporter") {
                    ForEach(FindingGroup.all(bench.safety.warnings)) { Notice($0.place + " : " + $0.first.message, .watch) }
                    Switch("J’ai lu ces points et je les accepte", isOn: $read)
                }
            }
            if demo { Notice("Ce projet d’essai passe tous les contrôles, mais aucun fichier n’est créé : son contenu n’est pas celui d’un vrai calculateur.") }
            if let done { after(done.folder) }
            Section("Relecture") {
                Text("Après l’écriture, relis le calculateur et ouvre le fichier obtenu. L’app dit s’il contient exactement ce que tu as exporté.").font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                Button("Vérifier une relecture") { verify() }.buttonStyle(PlateButton()).disabled(demo || w.maps.project?.shipments == nil && !ready)
                if let origin { Text(origin).font(.system(size: 13)).foregroundStyle(Theme.steel) }
                if let proof { Notice(proof.title + ". " + proof.message, proof.isSafe ? .good : .fault) }
            }
            Text("Une reprogrammation transforme le véhicule : elle se déclare, y compris à ton assurance.").font(.system(size: 13)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
        } footer: {
            if w.maps.unsaved { Button("Enregistrer une version") { naming = true }.buttonStyle(PlateButton()) }
            Button(demo ? "Contrôler l’export" : "Exporter dans un dossier") { save() }.buttonStyle(PlateButton(.main, wide: true)).disabled(!ready || working)
        }
        .sheet(isPresented: $naming) { VersionSheet(w: w) }
        .onChange(of: bench.draft.changes) { read = false; done = nil; proof = nil; origin = nil }
        .onChange(of: bench.turbo) { read = false; done = nil }
    }
    private func check(_ good: Bool, _ title: String, _ reason: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: good ? "checkmark.circle.fill" : "xmark.circle.fill").foregroundStyle(good ? Theme.green : Theme.red)
            Text(good ? title : reason ?? title).font(.system(size: 14, weight: .medium)).fixedSize(horizontal: false, vertical: true)
        }.accessibilityElement(children: .combine)
    }
    @ViewBuilder private func after(_ folder: URL) -> some View {
        Notice("Trois fichiers sont dans le dossier : l’original, le modifié et la liste des changements. Le modifié a été relu et comparé octet par octet.", .good)
        Section("Avant d’écrire") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(["Batterie chargée et chargeur branché, consommateurs éteints", "Ordinateur sur secteur, mise en veille coupée", "Fichier d’origine à portée, prêt à être réécrit", "Outil qui sait relire et réparer ce calculateur"], id: \.self) { Label($0, systemImage: "circle").font(.system(size: 14)) }
            }
            Button("Montrer le dossier") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }.buttonStyle(PlateButton())
        }
    }
    private func save() {
        var target: URL?
        if !demo {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = [w.vehicle.name, w.maps.project?.revision(bench.base ?? UUID())?.name ?? ""].joined(separator: ", ").replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            panel.message = "Un dossier sera créé avec l’original, le fichier modifié et le résumé."
            guard panel.runModal() == .OK, let url = panel.url else { return }
            guard !FileManager.default.fileExists(atPath: url.path) else { w.error = "Un élément porte déjà ce nom. Choisis-en un autre : l’app ne remplace jamais une cartographie."; return }
            target = url
        }
        working = true
        Task {
            defer { working = false }
            do {
                let export = try await w.maps.export(accepting: read)
                guard let target else { w.say("Contrôles réussis, aucun fichier créé"); return }
                try MapExport.write(export, original: bench.original, to: target)
                w.maps.shipped(export)
                done = (target, export)
                w.say("Cartographie exportée")
            } catch { w.error = error.localizedDescription }
        }
    }
    private func second() {
        guard let (data, url) = MapFile.pick("Choisis la seconde lecture du calculateur") else { return }
        if w.maps.confirm(data, written: MapFile.written(url)) { w.say("Les deux lectures sont identiques") }
    }
    private func verify() {
        guard let (data, _) = MapFile.pick("Choisis la relecture du calculateur") else { return }
        // The car may hold an earlier export than the version on the table.
        if let known = w.maps.project?.shipment(of: data) {
            origin = "Version \(known.version), exportée le \(known.date.moment)"
            proof = .identical
            return
        }
        origin = nil
        guard ready else {
            w.error = data == bench.original.firmware.data ? "Le calculateur contient encore le fichier d’origine." : "Cette relecture ne correspond à aucun fichier exporté depuis ce projet. Ne démarre pas et relis le calculateur."
            return
        }
        Task { do { proof = try await w.maps.export(accepting: read).verify(readBack: data) } catch { w.error = error.localizedDescription } }
    }
}

enum MapExport {
    /// All three files or nothing.
    static func write(_ export: Export, original: Calibration, to folder: URL) throws {
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
        do {
            let first = folder.appending(path: "original.bin")
            try original.firmware.data.write(to: first, options: .withoutOverwriting)
            guard try Data(contentsOf: first, options: .uncached) == original.firmware.data else { throw CocoaError(.fileWriteUnknown) }
            try export.write(to: folder.appending(path: "modifie.bin"))
            try Data(export.summary.utf8).write(to: folder.appending(path: "changements.txt"), options: .withoutOverwriting)
        } catch { try? files.removeItem(at: folder); throw error }
    }
}
