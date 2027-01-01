import GolfCore
import SwiftUI
import UniformTypeIdentifiers

private struct Unreadable: View {
    var body: some View {
        Notice("Le carnet est illisible. L’app n’y touche pas. Restaure une sauvegarde depuis Réglages, Mes données.", .fault)
    }
}

struct DuePage: View {
    @Bindable var w: Workshop
    private var log: ServiceLog { w.service.log }
    var body: some View {
        Page {
            if w.service.unreadable { Unreadable() } else {
                if log.latest == nil {
                    Row("Relever le compteur", "Sans kilométrage, seules les dates comptent", symbol: "gauge.with.needle") { w.path = [.service, .meter] }
                        .padding(.horizontal, -12)
                }
                if !log.reminders.isEmpty {
                    VStack(spacing: 2) {
                        ForEach(log.reminders) { item in
                            Row(title: item.title, detail: item.summary, symbol: item.entry.kind.icon, tint: item.state.color) {
                                w.open(.record(item.id, nil))
                            } trailing: { Text(item.state.label).foregroundStyle(item.state.color) }
                        }
                    }.padding(.horizontal, -12)
                }
                let known = Set(log.entries.filter { $0.removedAt == nil }.compactMap(\.schedule))
                let missing = ServiceSchedule.allCases.filter { !known.contains($0) && ($0 != .dieselFilter || w.vehicle.family.diesel) }
                if !missing.isEmpty {
                    Section("À renseigner") {
                        Text("Note la dernière fois, l’app propose la prochaine.").font(.system(size: 13)).foregroundStyle(Theme.steel)
                        VStack(spacing: 2) {
                            ForEach(missing, id: \.self) { item in
                                Row(item.title, item.pace, symbol: item.category.icon) { w.open(.record(nil, item)) }
                            }
                        }.padding(.horizontal, -12)
                        Text("Intervalles prudents pour une voiture de cet âge. Le carnet d’origine fait foi, surtout pour la distribution.")
                            .font(.system(size: 13)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !log.reminders.isEmpty {
                    Section("Me prévenir") {
                        Picked("Avant la date", threshold(\.warningDays), [(15, "15 jours"), (30, "1 mois"), (60, "2 mois"), (90, "3 mois")])
                        Picked("Avant le kilométrage", threshold(\.warningKm), [(500, "500 km"), (1_000, "1 000 km"), (2_000, "2 000 km"), (5_000, "5 000 km")])
                    }
                }
            }
        }
    }
    private func threshold(_ key: WritableKeyPath<ServiceLog, Int>) -> Binding<Int> {
        Binding(get: { log[keyPath: key] }, set: { value in
            var next = log
            next[keyPath: key] = value
            Task { do { try await w.service.save(next) } catch { w.error = error.localizedDescription } }
        })
    }
}

extension ServiceSchedule {
    var pace: String {
        let time = months.map { $0 % 12 == 0 ? ($0 == 12 ? "1 an" : "\($0 / 12) ans") : "\($0) mois" }
        return "Tous les " + [kilometers?.km, time].compactMap { $0 }.joined(separator: " ou ")
    }
}

struct LogPage: View {
    @Bindable var w: Workshop
    var body: some View {
        let history = w.service.log.history.sorted { $0.date > $1.date }
        let years = Dictionary(grouping: history) { Calendar.current.component(.year, from: $0.date) }
        Page {
            if w.service.unreadable { Unreadable() }
            else if history.isEmpty {
                Text("Note chaque vidange, pièce et facture. Le carnet suit la voiture, même à la revente.").font(.system(size: 14))
                    .foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
            }
            ForEach(years.keys.sorted(by: >), id: \.self) { year in
                let list = years[year] ?? []
                let total = list.compactMap(\.cost).reduce(0, +)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(String(year)).font(.display(26))
                        Spacer()
                        if total > 0 { Text(total.euros).font(.figure(17)) }
                    }
                    ForEach(list) { item in
                        Row(title: item.title, detail: [item.date.day, item.odometer?.km].compactMap { $0 }.joined(separator: " · "), symbol: item.kind.icon) {
                            w.open(.record(item.id, nil))
                        } trailing: {
                            HStack(spacing: 8) {
                                if !item.attachments.isEmpty { Image(systemName: "paperclip").accessibilityLabel("Avec justificatif") }
                                if let cost = item.cost { Text(cost.euros) }
                            }
                        }.padding(.horizontal, -12)
                    }
                }
            }
        } footer: {
            Button("Ajouter une intervention") { w.open(.record(nil, nil)) }.buttonStyle(PlateButton(.main, wide: true)).disabled(w.service.unreadable)
        }
    }
}

struct RecordPage: View {
    @Bindable var w: Workshop
    let id: UUID?
    let schedule: ServiceSchedule?
    @State private var draft: ServiceDraft?
    @State private var original: ServiceDraft?
    @State private var remove = false
    @State private var over = false
    @State private var saved = false

    var body: some View {
        Page {
            if let draft, let binding = Binding($draft) {
                form(draft, binding)
            }
        } footer: {
            if id != nil, draft?.item.id == id { Button("Supprimer") { remove = true }.buttonStyle(PlateButton()).disabled(w.service.busy) }
            if let entry = draft?.item, entry.id == id, w.service.log.reminders.contains(where: { $0.id == id }) {
                Button("C’est fait") { complete(entry) }.buttonStyle(PlateButton(wide: true))
            }
            Button("Enregistrer") { save() }.buttonStyle(PlateButton(.main, wide: true)).keyboardShortcut("s")
                .disabled(draft == nil || draft?.issue != nil || draft == original || w.service.busy)
        }
        .onAppear { if draft == nil { load() } }
        .onDisappear {
            guard let draft, draft != original, !saved else { return }
            w.unsaved = (.record(id, schedule), draft)
            w.say("Brouillon gardé, rouvre la fiche pour le reprendre")
        }
        .confirmationDialog("Supprimer cette fiche ?", isPresented: $remove) {
            Button("Supprimer", role: .destructive) { discard() }
        } message: { Text("Les justificatifs restent dans le dossier de l’app.") }
    }

    @ViewBuilder private func form(_ value: ServiceDraft, _ draft: Binding<ServiceDraft>) -> some View {
        if value.item.renews != nil { Notice("Cette fiche solde l’échéance. Indique la date et le kilométrage du jour.", .good) }
        Entry(value.item.isPlan ? "À faire" : "Intervention", draft.item.title, hint: "Vidange et filtre à huile")
        Picked("Domaine", draft.item.kind, ServiceKind.allCases.map { ($0, $0.rawValue) })
        if !value.item.isPlan {
            DatePicker("Date", selection: draft.item.date, in: ...Date.now, displayedComponents: .date).font(.system(size: 15, weight: .semibold))
            HStack(alignment: .top, spacing: 12) {
                Entry("Kilométrage", draft.km, hint: w.service.log.latest?.km.grouped ?? "150 000")
                Entry("Coût", draft.cost, hint: "89,90")
            }
            if let km = value.entry.odometer, w.service.log.inconsistent(km: km, on: value.item.date, ignoring: value.item.id) {
                Notice("Ce kilométrage contredit un autre relevé.", .watch)
            }
            Entry("Garage", draft.item.workshop, hint: "Moi-même")
        }
        Section("Prochaine échéance") {
            Entry("Au kilométrage", draft.nextKm, hint: "165 000")
            Switch("À une date", isOn: draft.hasDate)
            if value.hasDate { DatePicker("Échéance", selection: draft.nextDate, displayedComponents: .date).labelsHidden() }
            if let schedule = value.item.schedule {
                let due = schedule.suggestedDue(after: value.item.date, km: value.entry.odometer)
                Button("Appliquer l’intervalle conseillé") {
                    withAnimation(Theme.motion) {
                        if let km = due.km { draft.wrappedValue.nextKm = "\(km)" }
                        if let date = due.date { draft.wrappedValue.nextDate = date; draft.wrappedValue.hasDate = true }
                    }
                }.buttonStyle(PlateButton()).disabled(due.km == nil && due.date == nil)
                Text(schedule.pace).font(.system(size: 13)).foregroundStyle(Theme.steel)
            }
        }
        Section("Notes") {
            TextEditor(text: draft.item.notes).font(.system(size: 14)).scrollContentBackground(.hidden).padding(8).frame(height: 90)
                .background(Theme.tray, in: RoundedRectangle(cornerRadius: 8)).accessibilityLabel("Notes")
        }
        Section("Justificatifs") {
            ForEach(value.item.attachments) { file in
                Row(title: file.name, symbol: "doc", chevron: false) {
                    Task {
                        do { let url = try await w.service.perform { try $0.verifiedURL(for: file) }; NSWorkspace.shared.open(url) }
                        catch { w.error = error.localizedDescription }
                    }
                } trailing: { Text("Ouvrir") }.padding(.horizontal, -12)
            }
            ForEach(value.imports, id: \.self) { url in
                HStack {
                    Image(systemName: "doc.badge.plus").foregroundStyle(Theme.indigo)
                    Text(url.lastPathComponent).font(.system(size: 14))
                    Spacer()
                    Button("Retirer", systemImage: "xmark") { draft.wrappedValue.imports.removeAll { $0 == url } }.buttonStyle(RoundButton())
                }
            }
            Button { choose() } label: {
                Text(over ? "Relâche pour joindre" : "Dépose une facture ici ou clique pour choisir").font(.system(size: 14, weight: .medium))
                    .foregroundStyle(over ? Theme.indigo : Theme.steel).frame(maxWidth: .infinity).frame(height: 64)
                    .background(over ? Theme.indigo.opacity(0.1) : Theme.tray, in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .dropDestination(for: URL.self) { urls, _ in add(urls); return !urls.isEmpty } isTargeted: { value in withAnimation(.easeOut(duration: 0.15)) { over = value } }
        }
        if let issue = value.issue, value != original { Notice(issue, .watch) }
    }

    private func load() {
        let entry: Intervention
        if let id, let found = w.service.log.entries.first(where: { $0.id == id }) { entry = found }
        else { entry = Intervention(title: schedule?.title ?? "", kind: schedule?.category ?? .engine, schedule: schedule) }
        draft = ServiceDraft(entry: entry)
        original = draft
        if let kept = w.unsaved, kept.place == .record(id, schedule) { draft = kept.draft; w.unsaved = nil }
    }
    private func complete(_ entry: Intervention) {
        var next = ServiceDraft(entry: entry.completion())
        next.km = w.service.log.latest.map { "\($0.km)" } ?? ""
        original = nil
        withAnimation(Theme.motion) { draft = next }
    }
    private func add(_ urls: [URL]) { draft?.imports.append(contentsOf: urls.filter { draft?.imports.contains($0) == false }) }
    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf, .jpeg, .png, .heic]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { add(panel.urls) }
    }
    private func save() {
        guard let draft, draft.issue == nil else { return }
        var log = w.service.log
        log.record(draft.entry)
        Task {
            do {
                try await w.service.save(log, adding: draft.imports, to: draft.item.id)
                saved = true
                w.say("Fiche enregistrée")
                w.back()
            } catch { w.error = error.localizedDescription }
        }
    }
    private func discard() {
        var log = w.service.log
        guard let index = log.entries.firstIndex(where: { $0.id == id }) else { return }
        log.entries[index].removedAt = .now
        Task {
            do { try await w.service.save(log); saved = true; w.back(); w.say("Fiche supprimée") } catch { w.error = error.localizedDescription }
        }
    }
}

struct MeterPage: View {
    @Bindable var w: Workshop
    @State private var text = ""
    private var km: Int? { text.isEmpty ? nil : ServiceInput.mileage(text) }
    var body: some View {
        let log = w.service.log
        Page {
            if w.service.unreadable { Unreadable() } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text(log.latest?.km.km ?? "Aucun relevé").font(.figure(44)).contentTransition(.numericText())
                    if let date = log.latest?.date { Text("Relevé du \(date.day)").font(.system(size: 14)).foregroundStyle(Theme.steel) }
                }
                Entry("Compteur aujourd’hui", $text, hint: log.latest?.km.grouped ?? "150 000").onSubmit(save)
                if let km, log.inconsistent(km: km, on: .now) { Notice("Le compteur recule par rapport à un relevé précédent.", .watch) }
                if !log.readings.isEmpty {
                    Section("Relevés") {
                        ForEach(log.readings.sorted { $0.date > $1.date }) { reading in
                            HStack {
                                Text(reading.date.day).foregroundStyle(Theme.steel)
                                Spacer()
                                Text(reading.km.km).font(.figure(17))
                                Button("Supprimer ce relevé", systemImage: "xmark") { store { $0.readings.removeAll { $0.id == reading.id } } }.buttonStyle(RoundButton())
                            }.font(.system(size: 14))
                        }
                    }
                }
            }
        } footer: {
            Button("Enregistrer le relevé", action: save).buttonStyle(PlateButton(.main, wide: true)).disabled(km == nil || w.service.busy || w.service.unreadable)
        }
    }
    private func save() {
        guard let km else { return }
        store { $0.readings.append(MeterReading(km: km)) }
        text = ""
    }
    private func store(_ change: (inout ServiceLog) -> Void) {
        var log = w.service.log
        change(&log)
        let next = log
        Task { do { try await w.service.save(next); w.say("Compteur à jour") } catch { w.error = error.localizedDescription } }
    }
}
