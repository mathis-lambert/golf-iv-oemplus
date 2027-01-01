import GolfCore
import SwiftUI
import UniformTypeIdentifiers

/// What the printed file of the car holds. Kept between two exports.
struct DossierChoice: Codable, Equatable {
    var picture = true, state = true, repairs = true, service = true, health = true, units = true
    /// Personal facts stay out until asked for.
    var costs = false, serial = false, notes = false
}

struct DossierPage: View {
    @Bindable var w: Workshop
    @AppStorage("dossier" + (Archive.car.map { "." + $0 } ?? "")) private var saved = Data()
    @State private var choice = DossierChoice()
    @State private var trips = [DriveRun]()
    @State private var working = false
    var body: some View {
        Page {
            Text("Un PDF au format A4 : ce qu’est la voiture, ce qui a été fait, ce qui reste à faire. Il est créé sur ce Mac et ne part nulle part.")
                .font(.system(size: 14)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
            if w.demo { Notice("La voiture de démo est en service. Chaque page le dira en toutes lettres.", .watch) }
            Section("Contenu") {
                Switch("Photo de la voiture 3D", "Telle qu’elle est à l’écran", isOn: $choice.picture)
                Switch("État actuel", "Défauts lus et problèmes déclarés", isOn: $choice.state)
                Switch("Réparations", "Faites et en cours, avec leurs pièces", isOn: $choice.repairs)
                Switch("Carnet d’entretien", plural(w.service.log.history.count, "fiche"), isOn: $choice.service)
                Switch("Santé", "Dernière valeur de chaque suivi et sa plage", isOn: $choice.health)
                Switch("Calculateurs", "Références et codages lus", isOn: $choice.units)
            }
            Section("Avant de le partager") {
                Switch("Montrer les coûts", isOn: $choice.costs)
                Switch("Montrer le numéro de série", w.serial == nil ? "Pas encore lu sur cette voiture" : nil, isOn: $choice.serial).disabled(w.serial == nil)
                Switch("Montrer tes notes", isOn: $choice.notes)
            }
        } footer: {
            Button("Aperçu") { make(open: true) }.buttonStyle(PlateButton())
            Button("Enregistrer le PDF") { make(open: false) }.buttonStyle(PlateButton(.main, wide: true)).keyboardShortcut("s")
        }
        .disabled(working)
        .onAppear { if let known = try? JSONDecoder().decode(DossierChoice.self, from: saved) { choice = known } }
        .onChange(of: choice) { saved = (try? JSONEncoder().encode(choice)) ?? Data() }
        .task { trips = await w.recentTrips() }
    }
    private func make(open: Bool) {
        working = true
        defer { working = false }
        guard let data = Dossier(w: w, choice: choice, trips: trips).pdf() else { w.error = "Le PDF n’a pas pu être créé."; return }
        let name = "Dossier " + w.vehicle.name.replacingOccurrences(of: "/", with: "-") + ".pdf"
        do {
            if open {
                let file = FileManager.default.temporaryDirectory.appending(path: name)
                try data.write(to: file, options: .atomic)
                NSWorkspace.shared.open(file)
            } else {
                let panel = NSSavePanel()
                panel.allowedContentTypes = [.pdf]
                panel.nameFieldStringValue = name
                guard panel.runModal() == .OK, let url = panel.url else { return }
                try data.write(to: url, options: .atomic)
                w.say("Dossier enregistré")
            }
        } catch { w.error = "Enregistrement impossible. " + error.localizedDescription }
    }
}

extension Workshop {
    /// Serial number given by the engine itself.
    var serial: String? { checks.compactMap(\.report.vin).first }
}

/// Lays the records of the car out on A4 pages, as vector text.
@MainActor struct Dossier {
    let w: Workshop
    let choice: DossierChoice
    var trips = [DriveRun]()
    static let sheet = CGSize(width: 595, height: 842)
    private static let margin = 44.0
    private static let width = sheet.width - 2 * margin
    /// One block never spreads over two pages. A heading stays with the block after it.
    private struct Block { let view: AnyView; var heading = false }

    func pdf() -> Data? {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: Self.sheet)
        guard let target = CGDataConsumer(data: data), let context = CGContext(consumer: target, mediaBox: &box, [kCGPDFContextTitle: "Dossier " + w.vehicle.name] as CFDictionary) else { return nil }
        let pages = paginate(blocks())
        for (index, page) in pages.enumerated() {
            let renderer = ImageRenderer(content: PaperSheet(blocks: page, name: w.vehicle.name, demo: w.demo, number: index + 1, count: pages.count))
            renderer.proposedSize = ProposedViewSize(Self.sheet)
            context.beginPDFPage(nil)
            renderer.render { _, draw in draw(context) }
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    private func paginate(_ blocks: [Block]) -> [[AnyView]] {
        let room = Self.sheet.height - 2 * Self.margin - 26, gap = 9.0
        var pages = [[AnyView]](), page = [AnyView](), used = 0.0
        let heights = blocks.map { block -> Double in
            let renderer = ImageRenderer(content: block.view.frame(width: Self.width, alignment: .leading))
            var height = 0.0
            renderer.render { size, _ in height = size.height }
            return height
        }
        for (index, block) in blocks.enumerated() {
            let next = block.heading && index + 1 < blocks.count ? heights[index + 1] + gap : 0
            if used > 0, used + heights[index] + next > room { pages.append(page); page = []; used = 0 }
            page.append(block.view)
            used += heights[index] + gap
        }
        if !page.isEmpty { pages.append(page) }
        return pages
    }

    // MARK: Content

    private func blocks() -> [Block] {
        var list = [Block]()
        func add(_ view: some View) { list.append(Block(view: AnyView(view))) }
        func head(_ title: String, _ detail: String = "") {
            list.append(Block(view: AnyView(VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.display(24))
                if !detail.isEmpty { Text(detail).font(.system(size: 9)).foregroundStyle(Theme.steel) }
            }.padding(.top, 14)), heading: true))
        }
        cover(add)
        if choice.state { state(head, add) }
        if choice.repairs { repairs(head, add) }
        if choice.service { service(head, add) }
        if choice.health { health(head, add) }
        if choice.units { units(head, add) }
        add(Text("Créé avec Golf IV. Les défauts et les mesures viennent des lectures indiquées. Le reste a été saisi par le propriétaire.")
            .font(.system(size: 8.5)).foregroundStyle(Theme.steel).padding(.top, 14))
        return list
    }

    private func cover(_ add: (AnyView) -> Void) {
        let build = w.garage.current
        add(AnyView(VStack(alignment: .leading, spacing: 0) {
            Text(w.vehicle.name).font(.display(44))
            Text("Volkswagen Golf IV, dossier du \(Date.now.day)").font(.system(size: 11)).foregroundStyle(Theme.steel)
        }))
        if choice.picture, let picture = w.stage.portrait() {
            add(AnyView(Image(nsImage: picture).resizable().aspectRatio(contentMode: .fit).frame(width: Self.width).clipShape(RoundedRectangle(cornerRadius: 8))))
        }
        var facts = [("Moteur", w.vehicle.motor.map { "\($0.title) \($0.power) ch, \($0.code)" } ?? "Non précisé"), ("Année", String(build.year)), ("Boîte", w.vehicle.gearbox.rawValue),
                     ("Carrosserie", build.five ? "5 portes" : "3 portes"), ("Teinte", build.finish.name + ", " + build.finish.id)]
        if let latest = w.service.log.latest { facts.append(("Compteur", latest.km.km + " le " + latest.date.day)) }
        if choice.serial, let serial = w.serial { facts.append(("Numéro de série", serial)) }
        add(AnyView(LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .topLeading), count: 3), alignment: .leading, spacing: 10) {
            ForEach(facts, id: \.0) { name, value in
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.system(size: 8.5)).foregroundStyle(Theme.steel)
                    Text(value).font(.system(size: 11, weight: .semibold))
                }
            }
        }.padding(.top, 4)))
    }

    private func state(_ head: (String, String) -> Void, _ add: (AnyView) -> Void) {
        let state = w.state
        let read = state.readings.values.max()
        head("État actuel", read.map { "Dernière lecture des calculateurs le " + $0.day } ?? "Aucune lecture des calculateurs")
        for item in state.items.sorted(by: { $0.urgency > $1.urgency }) {
            var origin = "Déclaré"
            if case .repair(let id) = item.source, let code = w.repairs.first(where: { $0.id == id })?.code { origin = "Défaut " + Fault(code, 0).label }
            if case .fault(let module, let fault, _) = item.source { origin = module.title + ", " + fault.label }
            add(AnyView(line(item.title, origin + ", " + item.zone.title.lowercased(), item.urgency.title, item.urgency.tone.color)))
        }
        if state.items.isEmpty { add(AnyView(plain(read == nil ? "Rien n’est déclaré. Sans lecture, ce dossier ne dit rien des défauts en mémoire." : "Aucun défaut lu, rien de déclaré."))) }
    }

    private func repairs(_ head: (String, String) -> Void, _ add: (AnyView) -> Void) {
        let open = w.repairs.filter { $0.done == nil }, done = w.repairs.filter { $0.done != nil }.sorted { $0.done!.date > $1.done!.date }
        guard !w.repairs.isEmpty else { return }
        head("Réparations", plural(done.count, "faite") + ", \(open.count) en cours")
        for repair in open + done {
            let parts = w.book.articles(of: repair.id).map { ($0.quantity > 1 ? "\($0.quantity) × " : "") + $0.name + ($0.reference.isEmpty ? "" : " (\($0.reference))") }
            var details = [w.book.stage(repair).title]
            if let done = repair.done {
                details.append("le " + done.date.day + (done.km.map { " à " + $0.km } ?? ""))
                if !done.workshop.isEmpty { details.append(done.workshop) }
            } else if let planned = repair.planned { details.append("prévue le " + planned.day) }
            let cost = choice.costs ? w.book.cost(of: repair)?.euros ?? "" : ""
            let notes = choice.notes ? [repair.notes, repair.done?.note ?? ""].filter { !$0.isEmpty } : []
            add(AnyView(line(repair.title, ([details.joined(separator: ", ")] + (parts.isEmpty ? [] : ["Pièces : " + parts.joined(separator: ", ")]) + notes).joined(separator: "\n"), cost, Theme.ink)))
        }
    }

    private func service(_ head: (String, String) -> Void, _ add: (AnyView) -> Void) {
        let history = w.service.log.history.sorted { $0.date > $1.date }
        let total = history.compactMap(\.cost).reduce(0, +)
        head("Carnet d’entretien", plural(history.count, "fiche") + (choice.costs && total > 0 ? ", " + total.euros + " au total" : ""))
        for entry in history {
            let facts = [entry.date.day, entry.odometer?.km, entry.workshop.isEmpty ? nil : entry.workshop, entry.attachments.isEmpty ? nil : plural(entry.attachments.count, "facture") + " au dossier"].compactMap(\.self)
            add(AnyView(line(entry.title, facts.joined(separator: ", ") + (choice.notes && !entry.notes.isEmpty ? "\n" + entry.notes : ""), choice.costs ? entry.cost?.euros ?? "" : "", Theme.ink)))
        }
        if history.isEmpty { add(AnyView(plain("Le carnet est vide."))) }
    }

    private func health(_ head: (String, String) -> Void, _ add: (AnyView) -> Void) {
        let trends = w.trends(trips)
        guard !trends.isEmpty else { return }
        head("Santé", "Dernière valeur mesurée")
        for trend in trends {
            guard let last = trend.points.last else { continue }
            let range = trend.high.map { high in ", plage habituelle " + (trend.low.map { TrendCard.text($0) + " à " } ?? "jusqu’à ") + TrendCard.text(high) + " " + trend.unit } ?? ""
            add(AnyView(line(trend.title, "Le " + last.date.day + ", " + plural(trend.points.count, "relevé") + range, TrendCard.text(last.value) + " " + trend.unit, trend.fits(last.value) == false ? Theme.amber : Theme.ink)))
        }
    }

    private func units(_ head: (String, String) -> Void, _ add: (AnyView) -> Void) {
        var latest = [String: (date: Date, reading: Reading)]()
        for report in w.reports where (report.mode == .simulation) == w.demo && report.check == nil {
            for reading in report.readings where latest[reading.address].map({ $0.date < report.date }) ?? true { latest[reading.address] = (report.date, reading) }
        }
        guard !latest.isEmpty else { return }
        head("Calculateurs", "Lus par la prise diagnostic")
        for (_, item) in latest.sorted(by: { $0.key < $1.key }) {
            add(AnyView(line(item.reading.name, identity(item.reading) + "\nLu le " + item.date.day, item.reading.coding.map { String(format: "Codage %05d", $0) } ?? "", Theme.ink)))
        }
    }

    /// Engines and instruments add the chassis and immobiliser numbers to their identity.
    private func identity(_ reading: Reading) -> String {
        let text = reading.identity.trimmingCharacters(in: .whitespacesAndNewlines)
        return choice.serial ? text : Self.anonymous(text)
    }
    static func anonymous(_ text: String) -> String {
        text.replacing(/[A-Za-z0-9]{14,}/, with: "numéro masqué")
    }

    // MARK: Pieces

    private func plain(_ text: String) -> some View { Text(text).font(.system(size: 10.5)).foregroundStyle(Theme.ink) }
    private func line(_ title: String, _ detail: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Rectangle().fill(Theme.edge).frame(height: 0.8)
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 11, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                    if !detail.isEmpty { Text(detail).font(.system(size: 9.5)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 0)
                Text(value).font(.system(size: 11, weight: .semibold)).foregroundStyle(color)
            }
        }
    }
}

private struct PaperSheet: View {
    let blocks: [AnyView]
    let name: String
    let demo: Bool
    let number, count: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(blocks.indices, id: \.self) { blocks[$0] }
            Spacer(minLength: 0)
            HStack {
                Text(name + (demo ? ", VOITURE DE DÉMO, valeurs fictives" : "")).fontWeight(demo ? .bold : .regular).foregroundStyle(demo ? Theme.red : Theme.steel)
                Spacer()
                Text(verbatim: "\(number) / \(count)")
            }.font(.system(size: 8.5)).foregroundStyle(Theme.steel)
        }
        .foregroundStyle(Theme.ink).padding(44).frame(width: Dossier.sheet.width, height: Dossier.sheet.height, alignment: .topLeading)
        .background(.white).environment(\.colorScheme, .light).environment(\.locale, fr)
    }
}
