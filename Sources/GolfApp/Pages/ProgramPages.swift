import GolfCore
import SwiftUI

/// Documented options. The car in the garage plays each change before it is written.
struct AdjustmentsPage: View {
    @Bindable var w: Workshop
    let module: Module
    @State private var channels = [Int: Int]()
    @State private var absent = Set<Int>()
    @State private var wanted = [String: Int]()
    @State private var loaded = false
    @State private var review = false

    private var items: [Adjustment] { Adjustment.of(module) }

    var body: some View {
        Connected(w: w, module: module) { unit in
            Page {
                if !loaded {
                    ProgressView("Lecture des réglages").controlSize(.small)
                } else {
                    ForEach(items) { item in line(item, unit) }
                    if module == .comfort {
                        Notice("La numérotation des canaux change selon la génération du module. Essaie sur la voiture après chaque écriture.")
                    }
                }
            } footer: {
                let count = changes(unit).count
                if !wanted.isEmpty {
                    Button("Annuler") { withAnimation(Theme.motion) { wanted = [:]; preview(unit) } }.buttonStyle(PlateButton())
                }
                Button(count == 0 ? "Aucun changement" : "Vérifier \(plural(count, "changement"))") { review = true }
                    .buttonStyle(PlateButton(.main, wide: true)).disabled(count == 0)
            }
            .task(id: unit.identity) { await load(unit) }
            .sheet(isPresented: $review) {
                WriteSheet(w: w, unit: unit, lines: lines(unit), changes: changes(unit)) { wanted = [:]; Task { await load(w.unit ?? unit) } }
            }
        }
        .onDisappear { w.stage.lamps = [] }
    }

    @ViewBuilder private func line(_ item: Adjustment, _ unit: UnitInfo) -> some View {
        let stored = item.current(coding: unit.coding, channels: channels)
        if let stored, item.accepts(stored), item.trusts(coding: unit.coding) {
            let value = wanted[item.id] ?? stored
            let changed = wanted[item.id].map { $0 != stored } ?? false
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 2).fill(changed ? Theme.indigo : .clear).frame(width: 4)
                VStack(alignment: .leading, spacing: 4) {
                    switch item.kind {
                    case .toggle:
                        Switch(item.title, item.detail, isOn: Binding(get: { value == 1 }, set: { set(item, $0 ? 1 : 0, stored, unit) }))
                    case .number(let range, let unitName):
                        Amount(item.title, Binding(get: { value }, set: { set(item, $0, stored, unit) }), range, unit: " " + unitName)
                        Text(item.detail).font(.system(size: 13)).foregroundStyle(Theme.steel)
                    case .choice(let list):
                        Picked(item.title, Binding(get: { value }, set: { set(item, $0, stored, unit) }), list.sorted { $0.key < $1.key }.map { ($0.key, $0.value) })
                    case .reset(let target):
                        Switch(item.title, item.detail, isOn: Binding(get: { wanted[item.id] == target }, set: { on in
                            withAnimation(Theme.motion) { wanted[item.id] = on ? target : nil }
                        }))
                    }
                }
            }.fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.steel)
                Text(stored == nil ? "Ce calculateur ne propose pas ce réglage." : !item.trusts(coding: unit.coding) ? "Le codage \(String(format: "%05d", unit.coding ?? 0)) ne suit pas la documentation connue, l’app n’y touche pas." : "Valeur \(stored ?? 0) inconnue, l’app n’y touche pas.")
                    .font(.system(size: 13)).foregroundStyle(Theme.steel)
            }.padding(.leading, 14).padding(.vertical, 6)
        }
    }

    private func set(_ item: Adjustment, _ value: Int, _ stored: Int, _ unit: UnitInfo) {
        withAnimation(Theme.motion) { wanted[item.id] = value == stored ? nil : value }
        preview(unit, playing: value == 1 ? item.effect : nil)
    }

    private func value(_ effect: Adjustment.Effect, _ unit: UnitInfo) -> Bool {
        items.first { $0.effect == effect }.map { (wanted[$0.id] ?? $0.current(coding: unit.coding, channels: channels)) == 1 } ?? false
    }

    private func preview(_ unit: UnitInfo, playing effect: Adjustment.Effect? = nil) {
        if module == .cluster {
            w.stage.lamps = Set([(Adjustment.Effect.pads, ClusterLamp.pads), (.belt, .belt), (.washer, .washer), (.display, .display)]
                .filter { value($0.0, unit) }.map(\.1))
        }
        guard let effect else { return }
        Task { await play(effect) }
    }

    private func play(_ effect: Adjustment.Effect) async {
        let stage = w.stage
        func wait(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
        func flash(_ count: Int) async {
            for _ in 0..<count {
                stage.twin.confirmation = true
                await wait(360)
                stage.twin.confirmation = false
                await wait(260)
            }
        }
        switch effect {
        case .flashLock: stage.twin.locked = true; await flash(1)
        case .flashUnlock: stage.twin.locked = false; await flash(2)
        case .hornLock, .hornUnlock: NSSound(named: "Tink")?.play()
        case .driverDoor:
            stage.twin[.fl] = Door.fl.limit
            await wait(1_100)
            stage.twin[.fl] = 0
        case .autoLock: stage.twin.locked = true
        case .autoUnlock: stage.twin.locked = false
        case .pads, .belt, .washer, .display: break
        }
    }

    private func load(_ unit: UnitInfo) async {
        let numbers = items.compactMap { item -> Int? in if case .channel(let n) = item.store { n } else { nil } }
        do {
            channels = try await w.ask { unit in
                var found = [Int: Int]()
                for number in numbers {
                    do { found[number] = try unit.adaptation(UInt8(number)) } catch LinkError.refused {}
                }
                return found
            }
            withAnimation(Theme.motion) { loaded = true }
            preview(unit)
        } catch { w.report(error) }
    }

    /// Coding options add up into a single write.
    private func changes(_ unit: UnitInfo) -> [Change] {
        var coding = unit.coding
        var list = [Change]()
        for item in items {
            guard let value = wanted[item.id], let change = item.change(to: value, coding: coding) else { continue }
            if case .coding(let next) = change { coding = next } else { list.append(change) }
        }
        if let coding, coding != unit.coding { list.append(.coding(coding)) }
        return list
    }
    private func lines(_ unit: UnitInfo) -> [WriteLine] {
        items.compactMap { item in
            guard let value = wanted[item.id], let stored = item.current(coding: unit.coding, channels: channels) else { return nil }
            func name(_ value: Int) -> String {
                switch item.kind {
                case .toggle: value == 1 ? "Oui" : "Non"
                case .number(_, let unit): "\(value) \(unit)"
                case .choice(let list): list[value] ?? "\(value)"
                case .reset: "\(value)"
                }
            }
            return WriteLine(title: item.title, from: name(stored), to: name(value))
        }
    }
}

struct WriteLine: Identifiable { let title: String, from: String, to: String; var id: String { title } }

/// Last look before anything is written.
struct WriteSheet: View {
    @Bindable var w: Workshop
    let unit: UnitInfo
    let lines: [WriteLine]
    let changes: [Change]
    let done: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var recognised = false
    @State private var battery = false

    private var known: Bool { w.canWrite }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(w.demo ? "Écrire dans la voiture de démo" : "Écrire dans ta voiture").font(.display(32))
            VStack(spacing: 0) {
                ForEach(lines) { line in
                    HStack {
                        Text(line.title).font(.system(size: 14, weight: .semibold))
                        Spacer()
                        Text(line.from).foregroundStyle(Theme.steel)
                        Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.steel)
                        Text(line.to).fontWeight(.bold)
                    }.font(.system(size: 14)).padding(.vertical, 9)
                }
            }
            if !w.demo {
                if !known {
                    Notice("Première écriture sur ce calculateur. Compare la référence \(unit.identity) à l’étiquette ou à un relevé VCDS.", .watch)
                    Switch("La référence lue est la bonne", isOn: $recognised)
                }
                Switch("Contact mis, moteur arrêté, batterie chargée", isOn: $battery)
            }
            Text("Les valeurs actuelles sont copiées avant l’écriture, puis chaque valeur est relue. Tu pourras revenir en arrière depuis Sauvegardes.")
                .font(.system(size: 13)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Annuler") { dismiss() }.buttonStyle(PlateButton()).keyboardShortcut(.cancelAction).disabled(w.busy)
                Button(w.busy ? "Écriture…" : "Écrire et relire") {
                    if !known { w.recognise() }
                    Task {
                        let outcome = await w.write(changes)
                        dismiss()
                        if outcome != .nothing { done() }
                    }
                }.buttonStyle(PlateButton(.main, wide: true)).disabled(w.busy || (!w.demo && (!battery || (!known && !recognised))))
            }
        }
        .padding(26).frame(width: 480).background(Theme.sheet).foregroundStyle(Theme.ink).interactiveDismissDisabled(w.busy)
    }
}

struct ChannelsPage: View {
    @Bindable var w: Workshop
    let module: Module
    @State private var channel = 1
    @State private var stored: Int?
    @State private var text = ""
    @State private var message: String?
    @State private var review = false

    private var value: Int? { Int(text).flatMap { (0...65_535).contains($0) ? $0 : nil } }
    var body: some View {
        Connected(w: w, module: module) { unit in
            Page {
                HStack(spacing: 12) {
                    Button("Canal précédent", systemImage: "minus") { channel -= 1 }.disabled(channel <= 0)
                    VStack(spacing: 0) {
                        Text("Canal").font(.system(size: 12)).foregroundStyle(Theme.steel)
                        Text(String(format: "%02d", channel)).font(.figure(34)).contentTransition(.numericText(value: Double(channel)))
                    }.frame(width: 80)
                    Button("Canal suivant", systemImage: "plus") { channel += 1 }.disabled(channel >= 99)
                    Spacer()
                }.buttonStyle(RoundButton()).buttonRepeatBehavior(.enabled).animation(.snappy, value: channel)
                if module.protects(channel: channel) {
                    Notice("Canal protégé. Il touche aux clés, au kilométrage ou à la remise à zéro des valeurs apprises.", .fault)
                } else if let message {
                    Notice(message, .watch)
                } else if let stored {
                    if let known = Adjustment.of(module).first(where: { $0.store == .channel(channel) }) {
                        Text(known.title).font(.system(size: 16, weight: .semibold))
                        Text(known.detail).font(.system(size: 13)).foregroundStyle(Theme.steel)
                    }
                    else if let known = w.labels(for: module)?.channels.first(where: { $0.number == channel }) {
                        Text(known.title).font(.system(size: 16, weight: .semibold))
                        Text(known.detail).font(.system(size: 13)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
                        if let low = known.low, let high = known.high { Text(verbatim: "De \(low) à \(high) \(known.unit ?? "")").font(.system(size: 13, weight: .semibold)) }
                        if known.risk != .low { Notice("Note la valeur actuelle et avance par petits pas.", .watch) }
                    }
                    HStack {
                        Text("Valeur enregistrée").font(.system(size: 14))
                        Spacer()
                        Text(verbatim: "\(stored)").font(.figure(26))
                    }
                    Entry("Nouvelle valeur", $text, hint: "0 à 65535")
                } else {
                    ProgressView().controlSize(.small)
                }
                if unit.capabilities.contains(.login) {
                    Row("Canal verrouillé ?", "Certains demandent un code d’accès", symbol: "key") { w.open(.access(module)) }.padding(.horizontal, -12)
                }
            } footer: {
                Button("Vérifier et écrire") { review = true }.buttonStyle(PlateButton(.main, wide: true))
                    .disabled(value == nil || value == stored || stored == nil || module.protects(channel: channel))
            }
            .onAppear { channel = module == .comfort || module == .cluster ? 3 : 1 }
            .task(id: channel) { await read() }
            .sheet(isPresented: $review) {
                if let value, let stored {
                    WriteSheet(w: w, unit: unit, lines: [.init(title: "Canal \(channel)", from: "\(stored)", to: "\(value)")],
                               changes: [.adaptation(channel: channel, value: value)]) { Task { await read() } }
                }
            }
        }
    }
    private func read() async {
        stored = nil
        message = nil
        text = ""
        guard !module.protects(channel: channel) else { return }
        // Holding the button skips the channels in between.
        try? await Task.sleep(for: .milliseconds(180))
        guard !Task.isCancelled else { return }
        do {
            let number = UInt8(channel)
            stored = try await w.ask { try $0.adaptation(number) }
        } catch LinkError.refused { message = "Ce calculateur n’a pas de canal \(channel)." }
        catch is CancellationError {} catch is Elsewhere {} catch { message = error.localizedDescription }
    }
}

struct CodingPage: View {
    @Bindable var w: Workshop
    let module: Module
    @State private var text = ""
    @State private var review = false
    private var value: Int? { text.count == 5 ? Int(text).flatMap { (0...32_767).contains($0) ? $0 : nil } : nil }

    var body: some View {
        Connected(w: w, module: module) { unit in
            Page {
                Text("Le codage dit au calculateur quel équipement est monté. Un mauvais code désactive des fonctions, il se corrige en réécrivant l’ancien.")
                    .font(.system(size: 14)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text("Codage actuel").font(.system(size: 14))
                    Spacer()
                    Text(String(format: "%05d", unit.coding ?? 0)).font(.figure(34)).tracking(3)
                }
                Entry("Nouveau codage", $text, hint: "5 chiffres")
                if text.count == 5, value == nil { Notice("Le codage va de 00000 à 32767.", .watch) }
                let options = Adjustment.of(module).filter { if case .coding = $0.store { true } else { false } }
                if !options.isEmpty, let coding = value ?? unit.coding {
                    Section("Ce que dit ce code") {
                        ForEach(options) { option in
                            HStack {
                                Text(option.title)
                                Spacer()
                                Text(option.current(coding: coding, channels: [:]) == 1 ? "Oui" : "Non").fontWeight(.bold)
                            }.font(.system(size: 14)).padding(.vertical, 4)
                        }
                    }
                }
                if let words = w.labels(for: module)?.coding {
                    Section("Comment il se compose") {
                        if let digits = words.digits { Text(digits).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true) }
                        ForEach(words.options ?? [], id: \.self) { option in
                            HStack { Text(option.title); Spacer(); Text(String(format: "%05d", option.amount)).font(.figure(15)) }.font(.system(size: 14)).padding(.vertical, 2)
                        }
                        Text("Relève toujours le code d’origine avant d’en écrire un autre.").font(.system(size: 13)).foregroundStyle(Theme.steel)
                    }
                } else if module == .gateway {
                    Notice("Passerelle : 1 boîte automatique avant 2001, 2 ABS, 4 airbags. Additionne les équipements présents.")
                }
            } footer: {
                Button("Vérifier et écrire") { review = true }.buttonStyle(PlateButton(.main, wide: true))
                    .disabled(value == nil || value == unit.coding)
            }
            .sheet(isPresented: $review) {
                if let value {
                    WriteSheet(w: w, unit: unit, lines: [.init(title: "Codage", from: String(format: "%05d", unit.coding ?? 0), to: String(format: "%05d", value))],
                               changes: [.coding(value)]) { text = "" }
                }
            }
        }
    }
}

struct BackupsPage: View {
    @Bindable var w: Workshop
    var body: some View {
        if w.backups.isEmpty {
            Page {
                Text("Avant chaque écriture, l’app copie ici les valeurs du calculateur. Rien n’a encore été écrit.")
                    .font(.system(size: 14)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
            }
        } else {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(w.backups) { backup in
                        Row(title: backup.module?.title ?? backup.address, detail: backup.date.moment, symbol: backup.module?.symbol ?? "cpu") {
                            w.open(.backup(backup.id))
                        } trailing: { if backup.demo { Text("Démo") } }
                    }
                }.padding(10)
            }
        }
    }
}

/// A copy taken before a write. Restoring goes through the same check as any other write.
struct BackupPage: View {
    @Bindable var w: Workshop
    let id: UUID
    @State private var review = false
    /// What the control unit holds now.
    @State private var present: [Change: Int]?
    var body: some View {
        if let backup = w.backups.first(where: { $0.id == id }), let module = backup.module {
            let unit = w.unit.flatMap { $0.module == module && $0.identity == backup.identity ? $0 : nil }
            let gaps = backup.changes.filter { change in present?[change].map { $0 != number(change) } ?? false }
            Page {
                Text(module.title).font(.system(size: 18, weight: .bold))
                Text(backup.identity).font(.system(size: 13)).foregroundStyle(Theme.steel).textSelection(.enabled)
                VStack(spacing: 10) {
                    ForEach(backup.changes, id: \.self) { change in
                        HStack {
                            Text(name(change, module))
                            Spacer()
                            if let now = present?[change], now != number(change) {
                                Text(value(change, now)).foregroundStyle(Theme.steel)
                                Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.steel)
                            }
                            Text(value(change)).font(.figure(18))
                        }.font(.system(size: 14))
                    }
                }
                if w.source == .none || !w.can(.units) {
                    Notice("Branche un câble KKL pour remettre ces valeurs.")
                } else if backup.demo != w.demo {
                    Notice(backup.demo ? "Cette copie vient de la voiture de démo." : "Cette copie vient de ta voiture. Branche un câble KKL pour la remettre.")
                } else if let message = w.unitError {
                    Notice(message, .fault)
                } else if w.unit != nil, unit == nil {
                    Notice("Le calculateur branché n’est pas celui de cette copie.", .fault)
                } else if present != nil, gaps.isEmpty {
                    Notice("Le calculateur contient déjà ces valeurs.", .good)
                } else if present != nil {
                    Text("À gauche la valeur d’aujourd’hui, à droite celle de la copie. Seules les différences sont écrites.").font(.system(size: 13)).foregroundStyle(Theme.steel)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } footer: {
                Button("Remettre ces valeurs") { review = true }.buttonStyle(PlateButton(.main, wide: true))
                    .disabled(unit == nil || backup.demo != w.demo || w.busy || gaps.isEmpty)
            }
            .task(id: unit) { present = nil; if let unit, backup.demo == w.demo { await compare(backup, unit) } }
            .sheet(isPresented: $review) {
                if let unit {
                    WriteSheet(w: w, unit: unit, lines: gaps.map { .init(title: name($0, module), from: value($0, present?[$0] ?? 0), to: value($0)) }, changes: gaps) { Task { await compare(backup, w.unit ?? unit) } }
                }
            }
        }
    }
    private func name(_ change: Change, _ module: Module) -> String {
        switch change {
        case .coding: "Codage"
        case .adaptation(let channel, _): Adjustment.of(module).first { $0.store == .channel(channel) }?.title ?? "Canal \(channel)"
        }
    }
    private func number(_ change: Change) -> Int {
        switch change { case .coding(let value): value; case .adaptation(_, let value): value }
    }
    private func value(_ change: Change, _ other: Int? = nil) -> String {
        let shown = other ?? number(change)
        return if case .coding = change { String(format: "%05d", shown) } else { "\(shown)" }
    }
    private func compare(_ backup: UnitBackup, _ unit: UnitInfo) async {
        let changes = backup.changes
        do {
            present = try await w.ask { open in
                var found = [Change: Int]()
                for change in changes {
                    switch change {
                    case .coding: found[change] = open.coding
                    case .adaptation(let channel, _): if let number = UInt8(exactly: channel) { found[change] = try open.adaptation(number) }
                    }
                }
                return found
            }
        } catch { w.report(error) }
    }
}
