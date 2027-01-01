import GolfCore
import SwiftUI

/// The car today: what the owner declared and what the last readings said.
struct StatePage: View {
    @Bindable var w: Workshop
    var body: some View {
        let state = w.state
        Page {
            if w.demo { Notice("Les défauts viennent de la voiture de démo. Tes déclarations restent les tiennes.") }
            if state.items.isEmpty {
                Notice(state.readings.isEmpty ? "Rien de déclaré, et aucun calculateur lu pour l’instant." : "Rien à signaler. Aucun défaut dans les dernières lectures.", state.readings.isEmpty ? .info : .good)
            }
            ForEach(Urgency.allCases.reversed(), id: \.self) { urgency in
                let list = state.items.filter { $0.urgency == urgency }
                if !list.isEmpty {
                    Section(urgency.title) {
                        VStack(spacing: 2) {
                            ForEach(list) { item in
                                Row(title: item.title, detail: detail(item), symbol: urgency.symbol, tint: urgency.tone.color) { w.open(item) } trailing: {
                                    if case .repair(let id) = item.source, let repair = w.book.repairs.first(where: { $0.id == id }) {
                                        let stage = w.book.stage(repair)
                                        Text(stage.title).foregroundStyle(stage.color)
                                    } else { Text("Non suivi") }
                                }
                            }
                        }.padding(.horizontal, -12)
                    }
                }
            }
            let check = w.repairs.filter { w.book.stage($0) == .toCheck }
            if !check.isEmpty {
                Section("À confirmer par un scan") {
                    VStack(spacing: 2) {
                        ForEach(check) { repair in
                            Row(repair.title, "Faite le \(repair.done?.date.day ?? "")", symbol: "checkmark.circle", tint: Theme.green) { w.open(.repair(repair.id)) }
                        }
                    }.padding(.horizontal, -12)
                }
            }
            Section("Dernières lectures") {
                if state.readings.isEmpty {
                    Text("Un scan ajoute ici ce que les calculateurs ont en mémoire.").font(.system(size: 14)).foregroundStyle(Theme.steel)
                } else {
                    ForEach(state.readings.sorted { $0.value > $1.value }, id: \.key) { module, date in
                        HStack {
                            Text(module.title)
                            Spacer()
                            Text(date.moment).foregroundStyle(Theme.steel)
                        }.font(.system(size: 14))
                    }
                }
            }
        } footer: {
            Button("Scanner") { w.path = [.diagnostic, .scan] }.buttonStyle(PlateButton())
            Button("Déclarer un problème") { w.open(.declare(nil)) }.buttonStyle(PlateButton(.main, wide: true)).keyboardShortcut("n")
        }
    }
    private func detail(_ item: CarState.Item) -> String {
        if case .fault(let module, let fault, _) = item.source {
            return "\(fault.label), \(module.title), \(fault.sporadic ? "intermittent" : "présent") le \(item.date.day)"
        }
        return "\(item.zone.title), depuis le \(item.date.day)"
    }
}

struct WorklistPage: View {
    @Bindable var w: Workshop
    var body: some View {
        let groups = Dictionary(grouping: w.repairs) { w.book.stage($0) }
        Page {
            if w.repairs.isEmpty {
                Text("Déclare ce qui ne va pas, ou suis un défaut lu par un scan. Tu retrouveras ici chaque réparation, ses pièces et son coût.")
                    .font(.system(size: 14)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(RepairStage.allCases, id: \.self) { stage in
                if let list = groups[stage], !list.isEmpty {
                    Section(stage.title) {
                        VStack(spacing: 2) {
                            ForEach(list.sorted { ($1.urgency, $0.created) < ($0.urgency, $1.created) }) { repair in
                                Row(title: repair.title, detail: detail(repair, stage), symbol: repair.kind.symbol, tint: stage.open ? repair.urgency.tone.color : Theme.green) {
                                    w.open(.repair(repair.id))
                                } trailing: { if let cost = w.book.cost(of: repair) { Text(cost.euros) } }
                            }
                        }.padding(.horizontal, -12)
                    }
                }
            }
        } footer: {
            Button("Déclarer un problème") { w.open(.declare(nil)) }.buttonStyle(PlateButton(.main, wide: true)).keyboardShortcut("n")
        }
    }
    private func detail(_ repair: Repair, _ stage: RepairStage) -> String {
        let when = repair.done.map { "faite le " + $0.date.day } ?? repair.planned.map { "prévue le " + $0.day } ?? "déclarée le " + repair.created.day
        return repair.zone.title + ", " + when + (repair.demo ? ", démo" : "")
    }
}

/// Declares something wrong, or corrects what was declared. The car itself is the list of parts.
struct DeclarePage: View {
    @Bindable var w: Workshop
    let id: UUID?
    @State private var draft = Repair(kind: .damage)
    @State private var ready = false
    /// The owner showed the place. Until then the name of the part suggests one.
    @State private var placed = false
    private var title: String { draft.title.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        Page {
            VStack(spacing: 2) {
                ForEach(Repair.Kind.allCases.filter { $0 != .code || draft.kind == .code }, id: \.self) { kind in
                    let on = draft.kind == kind
                    Row(title: kind.title, symbol: kind.symbol, tint: on ? Theme.indigo : Theme.ink, chevron: false, lit: on) {
                        withAnimation(Theme.motion) { draft.kind = kind }
                    } trailing: { if on { Image(systemName: "checkmark").foregroundStyle(Theme.indigo) } }
                }
            }.padding(.horizontal, -12)
            Entry(draft.kind == .upgrade ? "Ton idée" : "Ce qui ne va pas", $draft.title, hint: draft.kind.hint)
            ZonePicker(zone: $draft.zone, chosen: $placed)
            if draft.kind != .upgrade {
                Section("Gravité") {
                    Choice("Gravité", $draft.urgency, Urgency.allCases.map { ($0, $0.title) })
                    if draft.urgency == .stop { Notice("Fais remorquer la voiture ou répare-la sur place.", .fault) }
                }
            }
            Section("Notes") {
                TextEditor(text: $draft.notes).font(.system(size: 14)).scrollContentBackground(.hidden).padding(8).frame(height: 96)
                    .background(Theme.tray, in: RoundedRectangle(cornerRadius: 8)).accessibilityLabel("Notes")
                Text("Quand, dans quelles conditions, quel bruit : ce que tu oublieras dans un mois.").font(.system(size: 13)).foregroundStyle(Theme.steel)
            }
        } footer: {
            Button(id == nil ? "Déclarer" : "Enregistrer") { save() }.buttonStyle(PlateButton(.main, wide: true)).keyboardShortcut("s").disabled(title.isEmpty)
        }
        .onAppear {
            guard !ready else { return }
            ready = true
            if let id, let found = w.book.repairs.first(where: { $0.id == id }) { draft = found; placed = true }
            w.picking = draft.zone == .comfort ? .cabin : draft.zone
        }
        .onDisappear { w.picking = nil }
        .onChange(of: w.picking) { _, zone in if let zone, zone != draft.zone { draft.zone = zone; placed = true } }
        .onChange(of: draft.title) { if !placed, let zone = Zone.guess(draft.title) { draft.zone = zone } }
        .onChange(of: draft.zone) { _, zone in if w.picking != nil, w.picking != zone { w.picking = zone } }
    }
    private func save() {
        draft.title = title
        let value = draft
        guard w.edit({ book in
            if let index = book.repairs.firstIndex(where: { $0.id == value.id }) { book.repairs[index] = value } else { book.repairs.append(value) }
        }) else { return }
        w.say(id == nil ? "Déclaré" : "Enregistré")
        w.path = id == nil ? [.repairs, .worklist, .repair(value.id)] : Array(w.path.dropLast())
    }
}
