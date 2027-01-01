import GolfCore
import SwiftUI

/// One thing the search can lead to.
struct Find: Identifiable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let tint: Color
    let run: @MainActor (Workshop) -> Void
    /// Without accents or capitals, ready to be searched.
    fileprivate let plain: (title: String, detail: String, words: String)

    init(id: String, title: String, detail: String, symbol: String, tint: Color, words: String = "", run: @escaping @MainActor (Workshop) -> Void) {
        self.id = id
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.tint = tint
        self.run = run
        plain = (Self.plain(title), Self.plain(detail), Self.plain(words))
    }
    fileprivate static func plain(_ text: String) -> String { text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: fr).replacingOccurrences(of: "’", with: "'") }
    /// The fault codes never change: built once, on the first search.
    @MainActor private static let faults = FaultEntry.catalog.sorted { $0.key < $1.key }.map { fault($0.key, title: $0.value.title, words: $0.value.meaning) }
}

extension Find {
    /// Pages, control units, settings, paints, checks and fault codes, all in one list.
    @MainActor static func all(_ w: Workshop) -> [Find] {
        var list = [Find]()
        func page(_ path: [Place], _ detail: String, _ symbol: String, words: String = "") {
            guard let place = path.last else { return }
            list.append(.init(id: "\(path)", title: place.title(w), detail: detail, symbol: symbol, tint: path[0].tint(w), words: words) { $0.path = path })
        }
        for item in Place.main { page([item.place], item.detail, item.symbol) }
        for item in Place.main + [.init(place: .settings, detail: "", symbol: "gearshape")] {
            for next in item.place.menu { page([item.place, next.place], next.detail, next.symbol, words: next.place.why) }
        }
        for module in Module.usb { page([.diagnostic, .units, .unit(module)], "Calculateur \(module.id)", module.symbol, words: "ecu module") }
        for item in w.analyses { page([.analyses, .analysis(item.id)], "Analyse", "waveform.path.ecg") }
        for item in Adjustment.catalog {
            list.append(.init(id: item.id, title: item.title, detail: item.module == .comfort ? "Réglage du confort" : "Réglage du combiné",
                              symbol: "slider.horizontal.3", tint: Place.program.tint(w), words: item.detail) { $0.path = [.program, .comfort(item.module)] })
        }
        for item in w.repairs {
            list.append(.init(id: "repair\(item.id)", title: item.title, detail: "Réparation, " + w.book.stage(item).title.lowercased(), symbol: item.kind.symbol, tint: Place.repairs.tint(w), words: item.zone.title + " " + item.notes) {
                $0.path = [.repairs, .worklist, .repair(item.id)]
            })
        }
        for item in w.stock {
            let path: [Place] = item.order.map { [.repairs, .articles, .order($0)] } ?? item.repair.map { [.repairs, .worklist, .repair($0)] } ?? [.repairs, .articles]
            list.append(.init(id: "article\(item.id)", title: item.name, detail: "Pièce, " + w.book.stage(item).title.lowercased(), symbol: "shippingbox", tint: Place.repairs.tint(w), words: item.reference) { $0.path = path })
        }
        for item in w.service.log.history {
            list.append(.init(id: "entry\(item.id)", title: item.title, detail: "Carnet, " + item.date.day, symbol: "book.closed", tint: Place.service.tint(w), words: item.workshop + " " + item.notes) { $0.path = [.service, .log, .record(item.id, nil)] })
        }
        for module in Module.usb {
            for setting in w.labels(for: module)?.settings ?? [] { page([.diagnostic, .units, .unit(module), .basics(module), .basic(module, setting.group)], "Réglage de base, " + module.title.lowercased(), "slider.horizontal.below.rectangle") }
            for group in w.labels(for: module)?.groups ?? [] {
                list.append(.init(id: "group\(module.id)-\(group.number)", title: group.title, detail: String(format: "Mesures %03d, ", group.number) + module.title.lowercased(), symbol: "waveform", tint: Place.diagnostic.tint(w), words: group.fields.map(\.title).joined(separator: " ")) {
                    $0.block = group.number
                    $0.path = [.diagnostic, .units, .unit(module), .blocks(module)]
                })
            }
        }
        for item in Finish.range {
            list.append(.init(id: item.id, title: item.name, detail: "Peinture \(item.id)", symbol: "circle.fill", tint: Color(hex: item.rgb), words: "couleur teinte \(item.sales)") {
                $0.path = [.garage, .paint]
                $0.garage.current.color = item.id
            })
        }
        list.append(.init(id: "photo-night", title: w.stage.twin.night ? "Rallumer l’atelier" : "Passer de nuit", detail: "Vue 3D", symbol: "moon", tint: Theme.ink, words: "jour lumiere phares") {
            $0.stage.toggleNight()
        })
        list.append(.init(id: "aboard", title: w.stage.twin.inside ? "Sortir de la voiture" : "Monter à bord", detail: "Vue 3D", symbol: "steeringwheel", tint: Theme.ink, words: "interieur conducteur volant") {
            $0.stage.board()
        })
        return list + faults
    }

    @MainActor fileprivate static func fault(_ code: Int, title: String, words: String = "") -> Find {
        let fault = Fault(code, 0)
        let module = code >= 16_384 ? Module.engine : Module.usb.first { $0.zone == fault.entry?.zone } ?? .comfort
        return .init(id: "fault\(code)", title: title, detail: [fault.label, fault.standard].compactMap { $0 }.joined(separator: " · "), symbol: "exclamationmark.triangle.fill",
                     tint: Theme.red, words: "defaut code panne " + words) { $0.path = [.diagnostic, .fault(module, fault)] }
    }

    @MainActor static func search(_ text: String, in list: [Find], _ w: Workshop) -> [Find] {
        let query = plain(text.trimmingCharacters(in: .whitespaces))
        guard !query.isEmpty else { return Array(list.prefix(6)) }
        let parts = query.split(separator: " ").map(String.init)
        var found = [(Find, Int)]()
        for item in list {
            let (title, detail, words) = item.plain
            var score = 0
            for part in parts {
                if title.hasPrefix(part) { score += 8 }
                else if title.contains(" " + part) || title.contains("'" + part) { score += 6 }
                else if detail.contains(part) { score += 4 }
                else if part.count > 2, title.contains(part) || words.contains(part) { score += 1 }
                else { score = -100 }
            }
            if score > 0 { found.append((item, score)) }
        }
        var result = found.enumerated().sorted { ($1.element.1, $0.offset) < ($0.element.1, $1.offset) }.prefix(7).map(\.element.0)
        // Any code read elsewhere can be looked up, even without an explanation.
        if result.isEmpty, let code = code(query) { result = [fault(code, title: Fault(code, 0).title)] }
        return result
    }

    /// "17965", "00896", "P1557".
    static func code(_ text: String) -> Int? {
        if text.count == 5, let code = Int(text), code < 65_536 { return code }
        guard text.count == 5, text.hasPrefix("p"), let number = Int(text.dropFirst()) else { return nil }
        return switch number { case 0..<1000: 16_384 + number; case 1000..<2000: 17_408 + number - 1000; default: nil }
    }
}

/// Search over the whole app, opened with ⌘K.
struct FinderPanel: View {
    @Bindable var w: Workshop
    @State private var text = ""
    @State private var all = [Find]()
    @State private var rank = 0
    @FocusState private var typing: Bool
    private var found: [Find] { Find.search(text, in: all, w) }

    var body: some View {
        let found = found
        ZStack(alignment: .top) {
            Color.black.opacity(0.28).contentShape(Rectangle()).onTapGesture { w.finding = false }.accessibilityHidden(true)
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Image(systemName: "magnifyingglass").font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.steel)
                    TextField("Une page, un réglage, un code défaut", text: $text).textFieldStyle(.plain).font(.system(size: 20, weight: .medium))
                        .focused($typing).onSubmit { choose(found) }
                }.padding(.horizontal, 20).frame(height: 64)
                Rectangle().fill(Theme.edge).frame(height: 1)
                VStack(spacing: 2) {
                    ForEach(Array(found.enumerated()), id: \.element.id) { index, item in
                        line(item, on: index == rank).onTapGesture { rank = index; choose(found) }
                            .onHover { if $0 { rank = index } }
                            .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
                    }
                    if found.isEmpty { Text("Rien sous ce nom. Essaie un mot plus court ou un code à cinq chiffres.").font(.system(size: 14)).foregroundStyle(Theme.steel).padding(20) }
                }.padding(8)
            }
            .frame(width: 580).background(Theme.sheet, in: RoundedRectangle(cornerRadius: 16)).clipShape(RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.3), radius: 40, y: 16).padding(.top, 110)
        }
        .onAppear { all = Find.all(w); typing = true }
        .onChange(of: text) { rank = 0 }
        .onKeyPress(.downArrow) { rank = min(rank + 1, max(0, found.count - 1)); return .handled }
        .onKeyPress(.upArrow) { rank = max(0, rank - 1); return .handled }
        .onKeyPress(.escape) { w.finding = false; return .handled }
    }
    private func choose(_ list: [Find]) {
        guard list.indices.contains(rank) else { return }
        w.finding = false
        list[rank].run(w)
    }
    private func line(_ item: Find, on: Bool) -> some View {
        HStack(spacing: 14) {
            Image(systemName: item.symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(on ? .white : item.tint).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                Text(item.detail).font(.system(size: 13)).lineLimit(1).opacity(0.72)
            }
            Spacer(minLength: 0)
            if on { Image(systemName: "return").font(.system(size: 13, weight: .bold)) }
        }
        .foregroundStyle(on ? .white : Theme.ink).padding(.horizontal, 14).frame(height: 50)
        .background(on ? Theme.indigo : .clear, in: RoundedRectangle(cornerRadius: 10)).contentShape(Rectangle())
    }
}
