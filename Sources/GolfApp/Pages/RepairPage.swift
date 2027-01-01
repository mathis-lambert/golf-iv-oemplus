import GolfCore
import SwiftUI

/// One repair, from the day it was noticed to the reading that closes it.
struct RepairPage: View {
    @Bindable var w: Workshop
    let id: UUID
    @State private var remove = false
    @State private var undo = false
    @State private var article: Article?
    @State private var step = ""

    var body: some View {
        if let repair = w.book.repairs.first(where: { $0.id == id && $0.removedAt == nil }) {
            let stage = w.book.stage(repair)
            Page {
                VStack(alignment: .leading, spacing: 8) {
                    Text(repair.title).font(.system(size: 20, weight: .bold)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    HStack(spacing: 12) {
                        Label(stage.title, systemImage: "circle.fill").labelStyle(DotLabel()).foregroundStyle(stage.color)
                        if stage.open, repair.kind != .upgrade { Text(repair.urgency.title) }
                        Text(repair.zone.title)
                    }.font(.system(size: 13, weight: .semibold))
                }
                advice(repair, stage)
                if !repair.notes.isEmpty { Text(repair.notes).font(.system(size: 14)).lineSpacing(2).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
                if stage.open { plan(repair) }
                steps(repair, stage)
                parts(repair, stage)
                BeforeAfter(w: w, repair: repair)
                Section("Histoire") { Story(w: w, repair: repair) }
            } footer: { actions(repair, stage) }
            .sheet(item: $article) { ArticleSheet(w: w, draft: $0) }
            .confirmationDialog("Supprimer cette réparation ?", isPresented: $remove) {
                Button("Supprimer", role: .destructive) { w.back(); w.edit { $0.remove(repair: id) } }
            } message: { Text("Les pièces déjà commandées passent en réserve.") }
            .confirmationDialog("Rouvrir cette réparation ?", isPresented: $undo) {
                Button("Rouvrir") { Task { await w.reopen(repair) } }
            } message: { Text("Sa ligne quitte le carnet d’entretien et ses pièces redeviennent à monter.") }
        } else {
            Page { Text("Cette réparation n’existe plus.") }
        }
    }

    @ViewBuilder private func advice(_ repair: Repair, _ stage: RepairStage) -> some View {
        switch stage {
        case .returned: Notice("Le défaut est revenu depuis la réparation. Reprends-la : ce qui a été fait reste dans l’histoire.", .fault)
        case .toCheck: Notice("Efface le défaut, roule quelques kilomètres, puis relance un scan. S’il ne revient pas, la réparation se termine seule.")
        case .ready: Notice("Toutes les pièces sont là.", .good)
        default: EmptyView()
        }
        if let code = repair.code, let module = Module.allCases.first(where: { $0.id == repair.module }) {
            Row("Comprendre le défaut \(Fault(code, 0).label)", module.title, symbol: "book") { w.open(.fault(module, Fault(code, 0))) }.padding(.horizontal, -12)
        }
    }

    private func plan(_ repair: Repair) -> some View {
        Section("Quand") {
            Switch("Prévoir une date", isOn: Binding(get: { repair.planned != nil }, set: { on in
                change { $0.planned = on ? Calendar.current.date(byAdding: .day, value: 7, to: .now) : nil }
            }))
            if let date = repair.planned {
                DatePicker("Jour prévu", selection: Binding(get: { date }, set: { value in change { $0.planned = value } }), displayedComponents: .date)
                    .font(.system(size: 14))
                let late = w.book.articles(of: id).compactMap(\.order).compactMap { order in w.book.orders.first { $0.id == order }?.expected }.max()
                if let late, late > date { Notice("Une pièce est attendue le \(late.day), après cette date.", .watch) }
            }
        }
    }

    @ViewBuilder private func steps(_ repair: Repair, _ stage: RepairStage) -> some View {
        if stage.open || !repair.steps.isEmpty {
            Section("Étapes") {
                VStack(spacing: 0) {
                    ForEach(repair.steps) { item in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Button {
                                withAnimation(Theme.motion) { change { repair in repair.steps.firstIndex { $0.id == item.id }.map { repair.steps[$0].done.toggle() } } }
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 12) {
                                    Image(systemName: item.done ? "checkmark.circle.fill" : "circle").font(.system(size: 17)).foregroundStyle(item.done ? Theme.green : Theme.steel)
                                    Text(item.text).font(.system(size: 14)).strikethrough(item.done).foregroundStyle(item.done ? Theme.steel : Theme.ink).fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 0)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityAddTraits(item.done ? .isSelected : [])
                            if stage.open { Button("Retirer l’étape", systemImage: "xmark") { change { $0.steps.removeAll { $0.id == item.id } } }.buttonStyle(BareIcon()) }
                        }.padding(.vertical, 8)
                    }
                }
                if stage.open {
                    HStack(alignment: .bottom) {
                        Entry("Ajouter une étape", $step, hint: "Déposer le bouclier").onSubmit(addStep)
                        Button("Ajouter", action: addStep).buttonStyle(PlateButton()).disabled(step.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
        }
    }

    @ViewBuilder private func parts(_ repair: Repair, _ stage: RepairStage) -> some View {
        let list = w.book.articles(of: id)
        let shelf = w.stock.filter { $0.repair == nil && w.book.stage($0) == .received }
        if stage.open || !list.isEmpty {
            Section("Pièces") {
                if !list.isEmpty {
                    VStack(spacing: 2) {
                        ForEach(list) { item in ArticleRow(w: w, item: item) { article = item } }
                    }.padding(.horizontal, -12)
                }
                if let cost = w.book.cost(of: repair) {
                    HStack {
                        Text(stage.open ? "Coût à ce jour" : "Coût total").font(.system(size: 14, weight: .semibold))
                        Spacer()
                        Text(cost.euros).font(.figure(22))
                    }
                }
                if stage.open {
                    HStack {
                        Button("Ajouter une pièce", systemImage: "plus") { article = Article(repair: id) }.buttonStyle(PlateButton())
                        if !shelf.isEmpty {
                            Menu("Prendre en réserve") {
                                ForEach(shelf) { item in Button(item.name) { w.edit { book in book.articles.firstIndex { $0.id == item.id }.map { book.articles[$0].repair = id } } } }
                            }.menuStyle(PlateMenu())
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func actions(_ repair: Repair, _ stage: RepairStage) -> some View {
        if stage.open, stage != .returned {
            let wanted = w.book.articles(of: id).filter { w.book.stage($0) == .toOrder }
            Button("Supprimer") { remove = true }.buttonStyle(PlateButton())
            Button("Modifier") { w.open(.declare(id)) }.buttonStyle(PlateButton())
            if !wanted.isEmpty {
                Button("Commander") { w.basket = Set(wanted.map(\.id)); w.open(.order(nil)) }.buttonStyle(PlateButton(wide: true))
            }
            Button("C’est réparé") { w.open(.finish(id)) }.buttonStyle(PlateButton(.main, wide: true))
        } else if stage == .returned {
            Button("Reprendre la réparation") { withAnimation(Theme.motion) { _ = w.edit { $0.resume(id) } } }.buttonStyle(PlateButton(.main, wide: true))
        } else {
            Button("Rouvrir") { undo = true }.buttonStyle(PlateButton())
            if stage == .toCheck { Button("Lancer un scan") { w.path = [.diagnostic, .scan] }.buttonStyle(PlateButton(.main, wide: true)) }
            else if let entry = repair.done?.entry { Button("Voir dans le carnet") { w.path = [.service, .log, .record(entry, nil)] }.buttonStyle(PlateButton(.main, wide: true)) }
        }
    }

    private func addStep() {
        let text = step.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        change { $0.steps.append(.init(text)) }
        step = ""
    }
    private func change(_ edit: (inout Repair) -> Void) {
        w.edit { book in book.repairs.firstIndex { $0.id == id }.map { edit(&book.repairs[$0]) } }
    }
}

/// Small mark at the end of a line, quiet until the pointer comes.
struct BareIcon: ButtonStyle {
    func makeBody(configuration: ButtonStyleConfiguration) -> some View {
        configuration.label.labelStyle(.iconOnly).font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.steel)
            .frame(width: 26, height: 26).contentShape(Rectangle()).opacity(configuration.isPressed ? 0.5 : 1)
    }
}

/// Everything that happened, in order.
private struct Story: View {
    @Bindable var w: Workshop
    let repair: Repair
    private struct Event: Identifiable { let id = UUID(); let date: Date, text: String, color: Color; var report: UUID? }
    private var events: [Event] {
        var list = [Event(date: repair.created, text: repair.kind == .code ? "Suivi ouvert" : "Déclarée", color: Theme.steel)]
        for item in w.book.articles(of: repair.id) {
            if let order = w.book.orders.first(where: { $0.id == item.order }) { list.append(.init(date: order.date, text: "\(item.name), commandé" + (order.supplier.isEmpty ? "" : " chez \(order.supplier)"), color: Theme.indigo)) }
            if let date = item.received { list.append(.init(date: date, text: "\(item.name), reçu", color: Theme.indigo)) }
        }
        for done in repair.earlier + [repair.done].compactMap(\.self) {
            let place = done.workshop.isEmpty ? "" : ", " + done.workshop
            list.append(.init(date: done.date, text: "Réparation faite" + (done.km.map { " à \($0.km)" } ?? "") + place + (done.note.isEmpty ? "" : ". " + done.note), color: Theme.green))
        }
        // Consecutive readings that say the same thing make one line.
        var last: Bool?
        for sighting in repair.sightings.sorted(by: { $0.date < $1.date }) where sighting.erased != true && sighting.found != last {
            last = sighting.found
            list.append(.init(date: sighting.date, text: sighting.found ? "Défaut lu" + (sighting.sporadic ? ", intermittent" : ", présent") : "Défaut absent de la lecture", color: sighting.found ? Theme.red : Theme.green, report: sighting.report))
        }
        return list.sorted { $0.date < $1.date }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(events) { event in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Circle().fill(event.color).frame(width: 9, height: 9)
                    Text(event.text).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    if let report = event.report, w.reports.contains(where: { $0.id == report }) {
                        Button(event.date.moment) { w.open(.report(report)) }.buttonStyle(.plain).underline().foregroundStyle(Theme.indigo).font(.system(size: 13))
                    } else { Text(event.date.day).font(.system(size: 13)).foregroundStyle(Theme.steel) }
                }.padding(.vertical, 7)
            }
        }
    }
}

/// Closes a repair: what was fitted, when, for how much. Also writes the service book.
struct FinishPage: View {
    @Bindable var w: Workshop
    let id: UUID
    @State private var date = Date.now
    @State private var km = ""
    @State private var workshop = ""
    @State private var labour = ""
    @State private var note = ""
    @State private var fitted = Set<UUID>()
    @State private var ready = false
    private var issue: String? {
        if !km.isEmpty, ServiceInput.mileage(km) == nil { return "Entre un kilométrage entier." }
        if !labour.isEmpty, ServiceInput.cost(labour) == nil { return "Montant invalide. Exemple 49,90 €." }
        return nil
    }
    var body: some View {
        if let repair = w.book.repairs.first(where: { $0.id == id }) {
            let list = w.book.articles(of: id).filter { $0.fitted == nil }
            Page {
                Text(repair.title).font(.system(size: 18, weight: .bold))
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date).font(.system(size: 15, weight: .semibold))
                HStack(alignment: .top, spacing: 12) {
                    Entry("Kilométrage", $km, hint: w.service.log.latest?.km.grouped ?? "150 000")
                    Entry("Main-d’œuvre", $labour, hint: "0")
                }
                if let value = ServiceInput.mileage(km), w.service.log.inconsistent(km: value, on: date) { Notice("Ce kilométrage contredit un autre relevé.", .watch) }
                Entry("Qui l’a faite", $workshop, hint: "Moi-même")
                if !list.isEmpty {
                    Section("Pièces montées") {
                        ForEach(list) { item in
                            Switch(item.name, w.book.stage(item).title, isOn: Binding(get: { fitted.contains(item.id) }, set: { if $0 { fitted.insert(item.id) } else { fitted.remove(item.id) } }))
                        }
                        Text("Une pièce laissée de côté retourne en réserve si elle est achetée, sinon elle sort de la liste.").font(.system(size: 13)).foregroundStyle(Theme.steel)
                    }
                }
                Entry("Ce qui a été fait", $note, hint: "Couples de serrage, réglages, observations")
                if let issue { Notice(issue, .watch) }
                Text(repair.demo ? "Rien n’entre au carnet, cette réparation vient de la voiture de démo." : "La réparation entre au carnet d’entretien avec son coût.").font(.system(size: 13)).foregroundStyle(Theme.steel)
            } footer: {
                Button("Marquer comme faite") {
                    let done = Repair.Done(date: date, km: ServiceInput.mileage(km), workshop: workshop.trimmingCharacters(in: .whitespaces), note: note.trimmingCharacters(in: .whitespaces), labour: labour.isEmpty ? nil : ServiceInput.cost(labour))
                    Task { await w.finish(id, done, fitting: fitted) }
                }.buttonStyle(PlateButton(.main, wide: true)).keyboardShortcut("s").disabled(issue != nil || w.service.busy)
            }
            .onAppear {
                guard !ready else { return }
                ready = true
                fitted = Set(list.filter { w.book.stage($0) == .received }.map(\.id))
            }
        }
    }
}
