import GolfCore
import SwiftUI

/// Expected values under a reading, green or amber once the car has answered.
struct Expected: View {
    let field: UnitLabels.Field
    let value: Double?
    var body: some View {
        if let range = field.range {
            HStack(spacing: 5) {
                if let fits = field.fits(value) { Circle().fill(fits ? Theme.green : Theme.amber).frame(width: 7, height: 7).accessibilityLabel(fits ? "Dans la plage" : "Hors de la plage") }
                Text(range).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.steel).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
    }
}

/// The fields of one group, with their names and what to expect.
struct FieldGrid: View {
    let fields: [GolfCore.Measurement]
    let group: UnitLabels.Group?
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
            ForEach(Array(fields.enumerated()), id: \.offset) { index, field in
                let known = group.flatMap { $0.fields.indices.contains(index) ? $0.fields[index] : nil }
                VStack(alignment: .leading, spacing: 4) {
                    Text(known?.title ?? "Champ \(index + 1)").font(.system(size: 12)).foregroundStyle(Theme.steel).lineLimit(2).frame(height: 30, alignment: .topLeading)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(field.text).font(.figure(field.number == nil ? 17 : 28)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).contentTransition(.numericText())
                        Text(field.unit).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    }
                    if let known, known.speaks(field.unit) { Expected(field: known, value: field.number) }
                    if let bits = known?.bits { Flags(text: field.text, names: bits) }
                }
                .frame(maxWidth: .infinity, minHeight: 78, alignment: .topLeading).padding(12)
                .background(Theme.tray, in: RoundedRectangle(cornerRadius: 10))
                .help([known?.when, known?.note].compactMap(\.self).joined(separator: ". "))
            }
        }
        if let when = group?.fields.compactMap(\.when).first {
            Text("Plages attendues : " + when.prefix(1).lowercased() + when.dropFirst() + ".").font(.system(size: 13)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Flags that are on, in words.
private struct Flags: View {
    let text: String
    let names: [String: String]
    var body: some View {
        let bits = Array(text.filter { "01".contains($0) }.reversed())
        let on = bits.indices.filter { bits[$0] == "1" }.compactMap { names["\($0)"] }
        VStack(alignment: .leading, spacing: 2) { ForEach(on, id: \.self) { Text($0).font(.system(size: 12, weight: .medium)).fixedSize(horizontal: false, vertical: true) } }
    }
}

/// Which manual gives the names. A choice only when several could fit.
struct ManualPicker: View {
    @Bindable var w: Workshop
    let module: Module
    var body: some View {
        let list = w.manuals(for: module)
        if let labels = w.labels(for: module) {
            if list.count > 1 {
                Picked("Libellés", Binding(get: { labels.id }, set: { id in w.vehicle.labels = (w.vehicle.labels ?? [:]).merging([module.id: id]) { $1 } }), list.map { ($0.id, $0.title) })
            }
            if !labels.confirmed {
                Text("Ces noms viennent d’un calculateur proche. Vérifie que l’unité correspond avant de conclure.").font(.system(size: 13)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Text(module == .engine && w.vehicle.motor == nil ? "Précise ton moteur dans les réglages pour donner un nom à chaque champ." : "Aucun relevé public ne décrit ce calculateur, les champs gardent leur numéro.")
                .font(.system(size: 13)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct BlocksPage: View {
    @Bindable var w: Workshop
    let module: Module
    @State private var group = 1
    @State private var fields = [GolfCore.Measurement]()
    @State private var refused = false

    var body: some View {
        Connected(w: w, module: module) { unit in
            let labels = w.labels(for: module)
            let known = labels?.group(group)
            Page {
                HStack(spacing: 12) {
                    Button("Groupe précédent", systemImage: "minus") { group -= 1 }.disabled(group <= 0).keyboardShortcut(.leftArrow)
                    VStack(spacing: 0) {
                        Text("Groupe").font(.system(size: 12)).foregroundStyle(Theme.steel)
                        Text(String(format: "%03d", group)).font(.figure(34)).contentTransition(.numericText(value: Double(group)))
                    }.frame(width: 84)
                    Button("Groupe suivant", systemImage: "plus") { group += 1 }.disabled(group >= 255).keyboardShortcut(.rightArrow)
                    Spacer()
                    if let labels, !labels.groups.isEmpty {
                        Menu("Choisir") {
                            ForEach(labels.groups) { item in Button(String(format: "%03d  ", item.number) + item.title) { group = item.number } }
                        }.menuStyle(PlateMenu())
                    }
                }.buttonStyle(RoundButton()).buttonRepeatBehavior(.enabled).animation(.snappy, value: group)
                if let known { Text(known.title).font(.system(size: 17, weight: .bold)).fixedSize(horizontal: false, vertical: true) }
                if refused {
                    Notice("Ce calculateur ne propose pas le groupe \(group).", .watch)
                } else { FieldGrid(fields: fields, group: known) }
                ManualPicker(w: w, module: module)
            } footer: {
                if module == .engine { Button("Tracer la courbe") { w.path = [.analyses, .analysis(String(format: "groupe-%03d", group))] }.buttonStyle(PlateButton(wide: true)).disabled(refused) }
            }
            .onChange(of: w.block, initial: true) { _, next in if let next { group = next; w.block = nil } }
            .task(id: group) {
                fields = []
                refused = false
                while !Task.isCancelled {
                    do {
                        let number = UInt8(group)
                        let next = try await w.ask { try $0.group(number) }
                        if !Task.isCancelled { withAnimation(.easeOut(duration: 0.15)) { fields = next } }
                    } catch is LinkError where w.unit != nil {
                        refused = true
                        return
                    } catch { return }
                    try? await Task.sleep(for: .milliseconds(120))
                }
            }
        }
    }
}

/// Procedures the control unit runs by itself.
struct BasicsPage: View {
    @Bindable var w: Workshop
    let module: Module
    @State private var number = ""
    private var chosen: Int? { Int(number).flatMap { (0...255).contains($0) ? $0 : nil } }
    var body: some View {
        Connected(w: w, module: module) { unit in
            let settings = w.labels(for: module)?.settings ?? []
            Page {
                Text("Le calculateur commande une pièce ou réapprend ses butées pendant que tu regardes ses mesures. Il s’arrête quand tu quittes la page.")
                    .font(.system(size: 14)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
                if !settings.isEmpty {
                    VStack(spacing: 2) {
                        ForEach(settings) { item in
                            Row(title: item.title, detail: item.purpose, symbol: item.risk == .low ? "scope" : "exclamationmark.triangle", tint: item.risk == .low ? Theme.ink : Theme.amber) { w.open(.basic(module, item.group)) } trailing: {
                                Text(String(format: "%03d", item.group)).font(.figure(15))
                            }
                        }
                    }.padding(.horizontal, -12)
                }
                ManualPicker(w: w, module: module)
                Section("Autre groupe") {
                    HStack(alignment: .bottom) {
                        Entry("Numéro", $number, hint: "0 à 255")
                        Button("Ouvrir") { if let chosen { w.open(.basic(module, chosen)) } }.buttonStyle(PlateButton()).disabled(chosen == nil)
                    }
                    Text("Suis un manuel d’atelier de ton calculateur : un groupe non décrit ici peut commander n’importe quelle pièce.").font(.system(size: 13)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

struct BasicPage: View {
    @Bindable var w: Workshop
    let module: Module
    let group: Int
    @State private var ready = false
    @State private var running = false
    @State private var fields = [GolfCore.Measurement]()
    @State private var message: String?
    var body: some View {
        Connected(w: w, module: module) { unit in
            let labels = w.labels(for: module), setting = labels?.settings.first { $0.group == group }
            Page {
                if let setting { Text(setting.purpose).font(.system(size: 15)).lineSpacing(2).fixedSize(horizontal: false, vertical: true) }
                else { Notice("Ce groupe n’est pas décrit pour ton calculateur. Ne le lance qu’avec la procédure du constructeur sous les yeux.", .watch) }
                if setting?.risk == .high { Notice("Cette procédure agit sur la sécurité ou l’antipollution. Suis chaque condition.", .fault) }
                if running || !fields.isEmpty { FieldGrid(fields: fields, group: labels?.group(group)) }
                if let message { Notice(message, .watch) }
                if let setting {
                    Section("Avant de commencer") { list(setting.conditions, symbol: "checkmark.circle") }
                    Section("Déroulement") {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(setting.steps.enumerated()), id: \.offset) { index, step in
                                HStack(alignment: .firstTextBaseline, spacing: 12) {
                                    Text("\(index + 1)").font(.figure(18)).foregroundStyle(Theme.indigo).frame(width: 16)
                                    Text(step).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    if let success = setting.success { Notice("Réussi quand : " + success.prefix(1).lowercased() + success.dropFirst(), .good) }
                    if setting.login != nil { Row("Un code d’accès est demandé avant", symbol: "key") { w.open(.access(module)) }.padding(.horizontal, -12) }
                }
                if !w.canWrite { Recognise(w: w, unit: unit) }
                Switch("Conditions réunies, je surveille la voiture", isOn: $ready)
            } footer: {
                Button(running ? "Arrêter" : "Lancer le réglage") { running.toggle() }.buttonStyle(PlateButton(running ? .danger : .main, wide: true))
                    .disabled(!running && (!ready || !w.canWrite))
            }
            .task(id: running) { if running { await run() } }
            .onChange(of: ready) { if !ready { running = false } }
        }
    }
    private func list(_ items: [String], symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(items, id: \.self) { item in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: symbol).foregroundStyle(Theme.steel)
                    Text(item).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
    private func run() async {
        message = nil
        let number = UInt8(group)
        while !Task.isCancelled {
            do {
                let next = try await w.ask { try $0.basic(number) }
                if !Task.isCancelled { withAnimation(.easeOut(duration: 0.15)) { fields = next } }
            } catch is CancellationError { break } catch is Elsewhere { return } catch {
                message = (error as? LinkError) == .refused || (error as? LinkError) == .unsupported ? "Le calculateur refuse ce réglage dans cet état. Vérifie les conditions." : error.localizedDescription
                running = false
                break
            }
            try? await Task.sleep(for: .milliseconds(120))
        }
        // Whatever ended the loop, the control unit is told to stop.
        _ = await Task { try? await w.ask { $0.stop() } }.value
    }
}

/// The owner compares the reference once, before anything can be changed on this control unit.
struct Recognise: View {
    @Bindable var w: Workshop
    let unit: UnitInfo
    var body: some View {
        Notice("Première action sur ce calculateur. Compare la référence \(unit.identity) à son étiquette ou à un relevé VCDS.", .watch)
        Button("C’est bien ce calculateur") { withAnimation(Theme.motion) { w.recognise() } }.buttonStyle(PlateButton(wide: true))
    }
}

/// Access code: what it opens, one attempt, and a clear answer.
struct AccessPage: View {
    @Bindable var w: Workshop
    let module: Module
    @State private var text = ""
    @State private var sure = false
    @State private var result: Workshop.Access?
    @State private var failures = 0
    private var code: Int? { text.count == 5 ? Int(text).flatMap { (0...65_535).contains($0) ? $0 : nil } : nil }
    var body: some View {
        if let result, case .refused(let reason) = result, w.unit == nil {
            // The control unit hung up: the page must not look like a lost cable.
            Page {
                Notice(reason, .fault)
                Text("Attends une minute, contact coupé, avant de rouvrir ce calculateur.").font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                Button("Rouvrir le calculateur") { self.result = nil; text = ""; sure = false; w.reconnect() }.buttonStyle(PlateButton(.main))
            }
        } else { form }
    }
    private var form: some View {
        Connected(w: w, module: module) { unit in
            Page {
                Text("Un code à cinq chiffres ouvre certaines fonctions le temps de la liaison. L’app ne cherche jamais un code à ta place et n’envoie chaque code qu’une fois.")
                    .font(.system(size: 14)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
                switch result {
                case .accepted(let coding):
                    Notice("Code accepté. Les fonctions protégées sont ouvertes jusqu’à ce que tu quittes ce calculateur." + (coding != nil && coding != before ? " Le codage est passé à \(String(format: "%05d", coding ?? 0)), l’ancien est dans les sauvegardes." : ""), .good)
                    if unit.capabilities.contains(.adaptation) { Row("Adaptation", "Lire et changer un canal", symbol: "dial.medium") { w.open(.channels(module)) }.padding(.horizontal, -12) }
                    if unit.capabilities.contains(.basic) { Row("Réglages de base", symbol: "scope") { w.open(.basics(module)) }.padding(.horizontal, -12) }
                    if unit.capabilities.contains(.coding), unit.coding != nil { Row("Codage", symbol: "number") { w.open(.coding(module)) }.padding(.horizontal, -12) }
                case .refused(let reason): Notice(reason + (failures > 1 ? " C’est le deuxième refus : arrête-toi là et coupe le contact avant un autre essai." : ""), .fault)
                case nil: EmptyView()
                }
                let known = w.labels(for: module)?.logins ?? []
                if !known.isEmpty {
                    Section("Codes publiés pour ce calculateur") {
                        VStack(spacing: 2) {
                            ForEach(known) { item in
                                Row(title: String(format: "%05d", item.code), detail: item.purpose, symbol: "key", chevron: false) { text = String(format: "%05d", item.code) } trailing: { Text("Choisir") }
                            }
                        }.padding(.horizontal, -12)
                    }
                }
                Entry("Code", $text, hint: "5 chiffres").onChange(of: text) { sure = false }
                if !text.isEmpty, code == nil, text.count >= 5 { Notice("Un code va de 00000 à 65535.", .watch) }
                if !w.canWrite { Recognise(w: w, unit: unit) }
                Switch("J’ai vérifié ce code pour \(unit.part.isEmpty ? "ce calculateur" : unit.part)", "Un code peut activer une fonction dès l’envoi. Plusieurs erreurs bloquent l’accès un moment.", isOn: $sure)
            } footer: {
                Button(w.busy ? "Envoi…" : "Envoyer une fois") { Task { await send(unit) } }.buttonStyle(PlateButton(.main, wide: true))
                    .disabled(code == nil || !sure || !w.canWrite || w.busy)
            }
        }
    }
    @State private var before: Int?
    private func send(_ unit: UnitInfo) async {
        guard let code else { return }
        sure = false
        before = unit.coding
        let answer = await w.login(code)
        withAnimation(Theme.motion) { result = answer }
        if case .refused = answer { failures += 1 } else { text = "" }
    }
}
