import GolfCore
import SwiftUI

struct ScanPage: View {
    @Bindable var w: Workshop
    @State private var all = false

    var body: some View {
        if w.source == .none && w.scan.isEmpty {
            Page { NoLink(w: w) }
        } else {
            Page {
                if w.scan.isEmpty {
                    Text("L’app appelle chaque calculateur, lit sa mémoire et place les défauts sur la voiture. Rien n’est effacé.")
                        .font(.system(size: 14)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
                    Choice("Étendue", $all, [(false, "Les 5 principaux"), (true, "Tous sauf airbags")])
                    if !w.demo { Notice("Contact mis, moteur arrêté, frein à main serré.") }
                } else {
                    if let report = w.report, !w.scanning { verdict(report) }
                    VStack(spacing: 2) {
                        ForEach(w.scan, id: \.module) { module, state in ScanLine(w: w, module: module, state: state) }
                    }.padding(.horizontal, -12)
                }
            } footer: {
                if w.scanning {
                    Button("Arrêter") { w.stopScan() }.buttonStyle(PlateButton(wide: true))
                } else {
                    Button(w.scan.isEmpty ? "Lancer le scan" : "Scanner à nouveau") { w.startScan(all: all) }
                        .buttonStyle(PlateButton(.main, wide: true)).keyboardShortcut(.defaultAction)
                }
            }
        }
    }

    @ViewBuilder private func verdict(_ report: Report) -> some View {
        let count = report.faults.count
        if count == 0 {
            let whole = report.failures.isEmpty && report.unread == 0
            Notice(whole ? "Aucun défaut dans les calculateurs lus." : "Aucun défaut lu, mais la lecture est incomplète.", whole ? .good : .watch)
        } else {
            Notice("\(plural(count, "défaut")). Clique sur une étiquette de la voiture ou sur une ligne.", .fault)
        }
    }
}

private struct ScanLine: View {
    @Bindable var w: Workshop
    let module: Module
    let state: ScanState

    var body: some View {
        VStack(spacing: 0) {
            Row(title: module.title, detail: detail, symbol: module.symbol, tint: tint, chevron: !w.scanning && state != .absent) {
                if !w.scanning, state != .absent { w.open(.unit(module)) }
            } trailing: { mark }
            if case .faulty = state, let codes = w.report?.readings.first(where: { $0.module == module })?.codes {
                ForEach(codes) { fault in FaultRow(fault: fault) { w.open(.fault(module, fault)) } }.padding(.leading, 34)
            }
        }.animation(Theme.motion, value: state)
    }
    private var detail: String? {
        switch state {
        case .failed(let text): text
        case .absent: "Pas de réponse, sans doute non monté"
        case .unread: "Identifié, mais il refuse de donner sa mémoire"
        default: nil
        }
    }
    private var tint: Color {
        switch state {
        case .waiting, .absent: Theme.steel.opacity(0.6)
        case .reading: Theme.indigo
        case .clean: Theme.green
        case .faulty: Theme.red
        case .failed, .unread: Theme.amber
        }
    }
    @ViewBuilder private var mark: some View {
        switch state {
        case .waiting: Text("En attente")
        case .reading: ProgressView().controlSize(.small)
        case .clean: Image(systemName: "checkmark").foregroundStyle(Theme.green).accessibilityLabel("Sans défaut")
        case .faulty(let count): Text(plural(count, "défaut")).foregroundStyle(Theme.red)
        case .absent: EmptyView()
        case .failed, .unread: Image(systemName: "exclamationmark.triangle").foregroundStyle(Theme.amber)
        }
    }
}

struct FaultRow: View {
    let fault: Fault
    let action: () -> Void
    var body: some View {
        Row(title: fault.title, detail: [fault.symptom, fault.sporadic ? "Intermittent" : "Présent"].compactMap { $0 }.joined(separator: " · "),
            action: action) {
            Text(fault.label).font(.figure(15)).foregroundStyle(fault.sporadic ? Theme.amber : Theme.red)
        }
    }
}

struct UnitsPage: View {
    @Bindable var w: Workshop
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                group("Sur presque toutes les Golf IV", Module.common)
                group("Selon l’équipement", Module.usb.filter { !Module.common.contains($0) })
                Notice("Les airbags ne sont jamais interrogés. Certains de ces calculateurs supportent mal une lecture.")
                    .padding(12)
            }.padding(.horizontal, 10).padding(.vertical, 6)
        }
    }
    private func group(_ title: String, _ modules: [Module]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.steel).padding(.leading, 14).padding(.top, 8)
            ForEach(modules) { module in
                Row(title: module.title, symbol: module.symbol, hover: { inside in
                    let place = Place.unit(module)
                    w.preview = inside ? place : (w.preview == place ? nil : w.preview)
                }) { w.open(.unit(module)) } trailing: { Text(module.id).font(.figure(16)) }
            }
        }
    }
}

struct UnitPage: View {
    @Bindable var w: Workshop
    let module: Module
    var body: some View {
        Connected(w: w, module: module) { unit in
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(unit.identity).font(.figure(18)).textSelection(.enabled)
                        Text(unit.transport + (unit.coding.map { String(format: " · codage %05d", $0) } ?? ""))
                            .font(.system(size: 13)).foregroundStyle(Theme.steel)
                    }.padding(14)
                    if unit.capabilities.contains(.faults) {
                        Row("Défauts", "Lire, comprendre, effacer", symbol: "exclamationmark.triangle") { w.open(.faults(module)) }
                    }
                    if unit.capabilities.contains(.groups) {
                        Row("Mesures", "Valeurs en direct, groupe par groupe", symbol: "waveform.path.ecg") { w.open(.blocks(module)) }
                    }
                    if unit.capabilities.contains(.basic) {
                        Row("Réglages de base", "Faire apprendre ou vérifier une fonction", symbol: "scope") { w.open(.basics(module)) }
                    }
                    if unit.capabilities.contains(.actuators) {
                        Row("Actionneurs", "Faire bouger les pièces une à une", symbol: "bolt") { w.open(.outputs(module)) }
                    }
                    if module == .comfort || module == .cluster, unit.capabilities.contains(.adaptation) {
                        Row("Options connues", "Les réglages documentés, avec aperçu", symbol: "slider.horizontal.3") { w.open(.comfort(module)) }
                    }
                    if unit.capabilities.contains(.adaptation) {
                        Row("Adaptation", "Lire et changer un canal", symbol: "dial.medium") { w.open(.channels(module)) }
                    }
                    if unit.capabilities.contains(.coding), unit.coding != nil {
                        Row("Codage", "Déclarer l’équipement au calculateur", symbol: "number") { w.open(.coding(module)) }
                    }
                    if unit.capabilities.contains(.login) {
                        Row("Code d’accès", "Ouvrir une fonction protégée", symbol: "key") { w.open(.access(module)) }
                    }
                    Row("Fiche", "Identité et journal des trames", symbol: "info.circle") { w.open(.info(module)) }
                }.padding(.horizontal, 10).padding(.vertical, 6)
            }
        }
    }
}

struct FaultsPage: View {
    @Bindable var w: Workshop
    let module: Module
    @State private var confirm = false
    var body: some View {
        Connected(w: w, module: module) { unit in
            Page {
                if !w.memoryRead {
                    ProgressView("Lecture de la mémoire").controlSize(.small)
                } else if w.memory.isEmpty {
                    Notice("La mémoire est vide.", .good)
                } else {
                    VStack(spacing: 2) {
                        ForEach(w.memory) { fault in FaultRow(fault: fault) { w.open(.fault(module, fault)) } }
                    }.padding(.horizontal, -12)
                }
                if !w.memory.isEmpty, !w.canWrite {
                    Notice("Avant d’effacer, compare la référence \(unit.identity) à l’étiquette du calculateur ou à un relevé VCDS.", .watch)
                    Button("C’est bien ce calculateur") { withAnimation(Theme.motion) { w.recognise() } }.buttonStyle(PlateButton(wide: true))
                }
            } footer: {
                Button("Relire") { Task { await w.readFaults() } }.buttonStyle(PlateButton())
                Button("Effacer les défauts") { confirm = true }.buttonStyle(PlateButton(.main, wide: true))
                    .disabled(w.memory.isEmpty || w.busy || !w.canWrite)
            }
            .task(id: unit) { if !w.memoryRead { await w.readFaults() } }
            .confirmationDialog("Effacer la mémoire de « \(module.title) » ?", isPresented: $confirm) {
                Button("Effacer \(plural(w.memory.count, "défaut"))", role: .destructive) { Task { await w.clearFaults() } }
            } message: {
                Text("Une copie est enregistrée dans les rapports avant. Un défaut encore présent revient aussitôt.")
            }
        }
    }
}

struct FaultPage: View {
    @Bindable var w: Workshop
    let module: Module
    let fault: Fault
    var body: some View {
        Page {
            VStack(alignment: .leading, spacing: 8) {
                Text(fault.title).font(.system(size: 20, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 10) {
                    if w.lookup { Text("Code " + fault.label) } else {
                    Label(fault.sporadic ? "Intermittent" : "Présent", systemImage: "circle.fill").labelStyle(DotLabel())
                        .foregroundStyle(fault.sporadic ? Theme.amber : Theme.red)
                    }
                    if let symptom = fault.symptom { Text(symptom) }
                    if let standard = fault.standard { Text(standard).font(.figure(15)) }
                }.font(.system(size: 13, weight: .semibold))
            }
            if let entry = fault.entry {
                Text(entry.meaning).font(.system(size: 15)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                Notice(entry.urgency.advice, entry.urgency == .stop ? .fault : entry.urgency == .soon ? .watch : .info)
                if let signs = entry.signs { Section("Ce que tu peux remarquer") { Text(signs.joined(separator: ", ")).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true) } }
                if let causes = entry.causes { Section("Causes habituelles") { Text(causes.joined(separator: ", ")).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true) } }
                Section("À contrôler, dans l’ordre") { Checks(key: fault.label, items: entry.checks) }
                if entry.single == true { Text("Une seule source décrit ce code, ou les sources diffèrent. Recoupe avant d’acheter une pièce.").font(.system(size: 13)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true) }
            } else {
                Text("Ce code n’a pas encore d’explication dans l’app. Cherche-le avec la référence du calculateur, puis relève les mesures du même circuit.")
                    .font(.system(size: 15)).fixedSize(horizontal: false, vertical: true)
            }
            if fault.sporadic {
                Notice("Le défaut n’était plus présent au moment de la lecture. Efface-le, roule, puis relis pour savoir s’il revient.", .watch)
            }
            if !w.lookup, let repair = w.book.repair(for: fault.code, module: module.id, demo: w.demo) {
                let stage = w.book.stage(repair)
                Row(title: "Réparation suivie", detail: repair.title, symbol: "wrench.adjustable", tint: stage.color) { w.path = [.repairs, .worklist, .repair(repair.id)] } trailing: { Text(stage.title).foregroundStyle(stage.color) }
                    .padding(.horizontal, -12)
            }
            Row("Rechercher " + fault.label, "Ouvre le wiki Ross-Tech dans le navigateur", symbol: "arrow.up.right.square", chevron: false) {
                if let url = URL(string: "https://wiki.ross-tech.com/wiki/index.php/" + fault.label) { NSWorkspace.shared.open(url) }
            }.padding(.horizontal, -12)
        } footer: {
            if !w.lookup, w.book.repair(for: fault.code, module: module.id, demo: w.demo) == nil {
                Button("Suivre la réparation") { w.follow(module, fault) }.buttonStyle(PlateButton(wide: true))
            }
            if let analysis = related {
                Button("Ouvrir l’analyse " + analysis.title.lowercased()) { w.path = [.analyses, .analysis(analysis.id)] }
                    .buttonStyle(PlateButton(wide: true))
            }
            if !w.lookup, w.source != .none, w.place == .fault(module, fault), !w.path.contains(.faults(module)) {
                Button("Voir la mémoire") { w.path = [.diagnostic, .units, .unit(module), .faults(module)] }
                    .buttonStyle(PlateButton(.main, wide: true))
            }
        }
    }
    private var related: Analysis? {
        guard module == .engine, let zone = fault.entry?.zone else { return nil }
        return w.analyses.first { $0.zone == zone }
    }
}

struct DotLabel: LabelStyle {
    func makeBody(configuration: LabelStyleConfiguration) -> some View {
        HStack(spacing: 6) { Circle().frame(width: 8, height: 8); configuration.title }
    }
}

/// Steps the owner ticks while working under the bonnet. They survive a restart.
private struct Checks: View {
    let key: String
    let items: [String]
    @AppStorage private var done: String
    init(key: String, items: [String]) {
        self.key = key
        self.items = items
        // Each car has its own list. The first one keeps the name it always had.
        _done = AppStorage(wrappedValue: "", "controle." + (Archive.car.map { $0 + "." } ?? "") + key)
    }
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                let marks = Set(done.split(separator: ";").compactMap { Int($0) }), on = marks.contains(index)
                Button {
                    withAnimation(Theme.motion) { done = marks.symmetricDifference([index]).sorted().map { "\($0);" }.joined() }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 17))
                            .foregroundStyle(on ? Theme.green : Theme.steel).contentTransition(.symbolEffect(.replace))
                        Text(item).font(.system(size: 14)).strikethrough(on).foregroundStyle(on ? Theme.steel : Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }.padding(.vertical, 9).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

struct OutputsPage: View {
    @Bindable var w: Workshop
    let module: Module
    @State private var working = false
    @State private var ready = false
    private var ran: [Int] { w.test?.ran ?? [] }
    private var finished: Bool { w.test?.finished ?? false }
    private var allowed: Bool { w.canWrite && (w.demo || ready) }

    var body: some View {
        Connected(w: w, module: module) { unit in
            Page {
                Text("Le calculateur commande ses sorties l’une après l’autre, dans son ordre. Écoute et regarde la pièce réagir.")
                    .font(.system(size: 14)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
                if !w.demo {
                    Switch("Moteur arrêté, contact mis, frein à main serré", "Personne ne travaille près des ventilateurs ou des courroies.", isOn: $ready)
                    if module == .comfort { Notice("Ce test peut verrouiller les portes et bouger les vitres. Garde une clé sur toi et les mains hors des vitres.", .watch) }
                }
                if let aim = w.aim, ran.last != aim { Notice("Arrêt prévu sur : " + w.name(of: aim, in: module) + ".") }
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(ran.enumerated()), id: \.offset) { index, code in
                        let live = index == ran.count - 1 && !finished
                        HStack(spacing: 12) {
                            Image(systemName: live ? "bolt.fill" : "checkmark").foregroundStyle(live ? Theme.indigo : Theme.green).frame(width: 22)
                            Text(w.name(of: code, in: module)).font(.system(size: 15, weight: code == w.aim ? .bold : .medium))
                            Spacer()
                        }.padding(.vertical, 10).transition(.move(edge: .top).combined(with: .opacity))
                    }
                }
                if w.test?.refused == true { Notice("Ce calculateur n’accepte pas le test dans cet état. Contact mis, moteur arrêté, puis réessaie.", .watch) }
                if finished { Notice(w.aim != nil && ran.last != w.aim ? "Le calculateur n’a pas proposé cette sortie cette fois." : "Toutes les sorties ont été essayées.", .good) }
                if !w.canWrite { Recognise(w: w, unit: unit) }
            } footer: {
                if !ran.isEmpty, !finished { Button("Arrêter") { Task { await w.stopOutputs() } }.buttonStyle(PlateButton(.danger)) }
                if let aim = w.aim, ran.last != aim, !finished {
                    Button("Lancer : " + w.name(of: aim, in: module)) { act { _ = try await w.reachOutput(aim) } }.buttonStyle(PlateButton(.main, wide: true)).disabled(working || !allowed)
                } else {
                    Button(ran.isEmpty ? "Commencer le test" : finished ? "Recommencer" : "Sortie suivante") { w.aim = nil; act { try await w.stepOutput() } }
                        .buttonStyle(PlateButton(.main, wide: true)).disabled(working || !allowed)
                }
            }
        }
        .onDisappear { Task { await w.stopOutputs() } }
    }
    private func act(_ job: @escaping () async throws -> Void) {
        working = true
        Task {
            defer { working = false }
            do { try await job() } catch { w.report(error) }
        }
    }
}

struct InfoPage: View {
    @Bindable var w: Workshop
    let module: Module
    @State private var trace = [String]()
    var body: some View {
        Connected(w: w, module: module) { unit in
            Page {
                VStack(spacing: 10) {
                    line("Adresse", module.id)
                    line("Référence", unit.identity)
                    line("Protocole", unit.transport)
                    if let coding = unit.coding { line("Codage", String(format: "%05d", coding)) }
                    if let workshop = unit.workshop { line("Code atelier", String(format: "%05d", workshop)) }
                }
                Section("Journal des trames") {
                    Text(trace.isEmpty ? "Aucune trame" : trace.suffix(60).joined(separator: "\n"))
                        .font(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(12)
                        .background(Theme.tray, in: RoundedRectangle(cornerRadius: 10))
                }
            } footer: {
                Button("Copier la fiche", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString("\(module.id) \(module.title)\n\(unit.identity)\n\(unit.transport)\n\n" + trace.joined(separator: "\n"), forType: .string)
                    w.say("Fiche copiée")
                }.buttonStyle(PlateButton(wide: true))
            }.task { trace = (try? await w.ask { $0.trace }) ?? [] }
        }
    }
    private func line(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(Theme.steel)
            Spacer()
            Text(value).fontWeight(.semibold).multilineTextAlignment(.trailing).textSelection(.enabled)
        }.font(.system(size: 14))
    }
}

struct ReportsPage: View {
    @Bindable var w: Workshop
    var body: some View {
        if w.reports.isEmpty {
            Page {
                Text("Chaque scan est gardé ici, pour voir ce qui change d’une lecture à l’autre.").font(.system(size: 14))
                    .foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
                Button("Lancer un scan") { w.path = [.diagnostic, .scan] }.buttonStyle(PlateButton(.main))
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(w.reports) { report in
                        Row(title: report.date.moment, detail: report.summary, symbol: "circle.fill",
                            tint: report.faults.isEmpty ? Theme.green : Theme.red) { w.open(.report(report.id)) } trailing: {
                            if report.mode == .simulation { Text("Démo") }
                        }
                    }
                }.padding(10)
            }
        }
    }
}

struct ReportPage: View {
    @Bindable var w: Workshop
    let id: UUID
    @State private var remove = false
    var body: some View {
        if let report = w.reports.first(where: { $0.id == id }) {
            let previous = w.reports.first { $0.mode == report.mode && $0.date < report.date && !Set($0.readings.map(\.address)).isDisjoint(with: report.readings.map(\.address)) }
            Page {
                Text(report.summary + (report.mode == .simulation ? " · voiture de démo" : "")).font(.system(size: 14)).foregroundStyle(Theme.steel)
                if let previous { changes(report, previous) }
                ForEach(report.readings) { reading in
                    Section(reading.module?.title ?? reading.name) {
                        Text(reading.identity).font(.system(size: 13)).foregroundStyle(Theme.steel).textSelection(.enabled)
                        if let module = reading.module, let codes = reading.codes, !codes.isEmpty {
                            VStack(spacing: 0) { ForEach(codes) { fault in FaultRow(fault: fault) { w.open(.fault(module, fault)) } } }
                                .padding(.horizontal, -12)
                        } else {
                            Text(reading.faults == nil ? "Mémoire non lue" : "Aucun défaut").font(.system(size: 14, weight: .medium))
                                .foregroundStyle(reading.faults == nil ? Theme.amber : Theme.green)
                        }
                    }
                }
                ForEach(report.failures.sorted { $0.key < $1.key }, id: \.key) { address, reason in
                    Notice((Module.allCases.first { $0.id == address }?.title ?? address) + ". " + reason, .watch)
                }
            } footer: {
                Button("Supprimer", role: .destructive) { remove = true }.buttonStyle(PlateButton())
                Button("Enregistrer en texte") { export(report) }.buttonStyle(PlateButton(.main, wide: true))
            }
            .confirmationDialog("Supprimer ce rapport ?", isPresented: $remove) {
                Button("Supprimer", role: .destructive) { w.back(); w.remove(report: id) }
            }
        } else {
            Page { Text("Ce rapport n’existe plus.") }
        }
    }
    @ViewBuilder private func changes(_ report: Report, _ previous: Report) -> some View {
        let read = Set(report.readings.map(\.address)).intersection(previous.readings.map(\.address))
        let now = Set(report.faults.filter { read.contains($0.module.id) }.map { $0.module.id + " " + $0.fault.label })
        let before = Set(previous.faults.filter { read.contains($0.module.id) }.map { $0.module.id + " " + $0.fault.label })
        let new = now.subtracting(before).count, gone = before.subtracting(now).count
        if new + gone > 0 {
            Notice("Depuis le \(previous.date.moment) : \(plural(new, "défaut")) en plus, \(gone) en moins.", new > 0 ? .watch : .good)
        }
    }
    private func export(_ report: Report) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Golf-IV-\(report.date.formatted(.iso8601.year().month().day())).txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var lines = ["\(w.vehicle.name), \(w.vehicle.summary)", report.date.moment + (report.mode == .simulation ? ", voiture de démonstration" : ""), ""]
        for reading in report.readings {
            lines += ["\(reading.address) \(reading.name)", reading.identity, reading.transport]
            if let coding = reading.coding { lines.append(String(format: "Codage %05d", coding)) }
            lines += (reading.codes ?? []).map { "\($0.label) \($0.title), \($0.symptom ?? "statut \($0.status)"), \($0.sporadic ? "intermittent" : "présent")" }
            if reading.faults?.isEmpty == true { lines.append("Aucun défaut") }
            lines.append("")
        }
        lines += report.failures.map { "\($0.key) \($0.value)" }
        do { try lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8); w.say("Rapport enregistré") }
        catch { w.error = error.localizedDescription }
    }
}
