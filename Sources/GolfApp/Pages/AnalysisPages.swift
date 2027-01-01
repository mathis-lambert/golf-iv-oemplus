import Charts
import GolfCore
import SwiftUI

struct AnalysesPage: View {
    @Bindable var w: Workshop
    var body: some View {
        ScrollView {
            VStack(spacing: 4) {
                ForEach(w.analyses) { analysis in
                    Row(title: analysis.title, detail: analysis.question, symbol: analysis.moving ? "road.lanes" : "parkingsign.circle",
                        action: { w.open(.analysis(analysis.id)) }) { Text(analysis.moving ? "En roulant" : "À l’arrêt") }
                }
                if w.vehicle.motor == nil, !w.demo {
                    Row("Choisir mon moteur", "Les contrôles et les valeurs attendues en dépendent", symbol: "engine.combustion") { w.path = [.settings, .vehicle] }
                } else if w.analyses.isEmpty {
                    Notice("Aucun relevé public pour ce moteur. Les groupes de mesure restent lisibles, sans nom.").padding(12)
                }
                Row("Tous les groupes de mesure", "Le moteur en entier, sans guide", symbol: "square.grid.2x2") {
                    w.open(.blocks(.engine))
                }
            }.padding(10)
        }
    }
}

/// Live curves from one measuring block, with the conditions and the way to read them.
struct AnalysisPage: View {
    @Bindable var w: Workshop
    let analysis: Analysis
    private typealias Point = Capture.Point
    @State private var points = [Point]()
    @State private var fields = [GolfCore.Measurement]()
    @State private var running = false
    @State private var cursor: Double?
    @State private var refused = false

    private static let colors = [Theme.indigo, Theme.red, Theme.green, Theme.amber]
    @State private var marks = [Double]()
    @State private var kept = false
    /// Earlier run drawn behind this one.
    @State private var before: Capture?

    private var curve: [Point] { Capture.thin(points, to: 400) }
    private var saved: [Capture] { w.captures.filter { $0.analysis == analysis.id && $0.demo == w.demo } }
    private var shown: Point? {
        guard let cursor else { return points.last }
        return Capture.closest(points, to: cursor)
    }

    var body: some View {
        Connected(w: w, module: .engine) { _ in
            Page {
                Text(analysis.question).font(.system(size: 17, weight: .semibold))
                if points.isEmpty && !running && before == nil {
                    Section("Comment faire") {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(analysis.steps.enumerated()), id: \.offset) { index, step in
                                HStack(alignment: .firstTextBaseline, spacing: 12) {
                                    Text("\(index + 1)").font(.figure(18)).foregroundStyle(Theme.indigo).frame(width: 16)
                                    Text(step).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                } else { curves }
                if !saved.isEmpty, !running { history }
                if refused { Notice("Ce calculateur ne propose pas le groupe \(analysis.group). Essaie les groupes de mesure.", .watch) }
                Section("Comment lire") {
                    Text(analysis.reading).font(.system(size: 14)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    Text("Groupe \(String(format: "%03d", analysis.group)). \(w.labels(for: .engine)?.confirmed == true ? "Noms et plages viennent d’un manuel de ce moteur." : "Noms et plages viennent d’un moteur proche, vérifie que l’unité correspond.")")
                        .font(.system(size: 13)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
                }
            } footer: {
                if !points.isEmpty, !running {
                    Button("Exporter") { export() }.buttonStyle(PlateButton()).help("Fichier CSV pour un tableur")
                    Button(kept ? "Gardée" : "Garder") { keep() }.buttonStyle(PlateButton()).disabled(kept)
                }
                if running {
                    Button("Repère") { mark() }.buttonStyle(PlateButton()).disabled(points.isEmpty).keyboardShortcut("m", modifiers: []).help("Touche M")
                }
                Button(running ? "Arrêter" : points.isEmpty ? "Démarrer la mesure" : "Recommencer") {
                    if !running { points = []; marks = []; kept = false; cursor = nil; refused = false }
                    withAnimation(Theme.motion) { running.toggle() }
                }.buttonStyle(PlateButton(.main, wide: true)).keyboardShortcut(.space, modifiers: [])
            }
            .task(id: running) { if running { await measure() } }
        }
        .task(id: w.unit) { if w.demo { w.demoPace(moving: analysis.moving) } }
        .onDisappear { w.demoPace(moving: false) }
    }

    @ViewBuilder private var curves: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
            ForEach(Array(analysis.fields.enumerated()), id: \.offset) { index, field in
                let rank = analysis.pair.firstIndex(of: index)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        if let rank { RoundedRectangle(cornerRadius: 2).fill(Self.colors[rank]).frame(width: 14, height: 4) }
                        Text(field.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.steel)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(text(index)).font(.figure(30)).monospacedDigit()
                        Text(index < fields.count ? fields[index].unit : "").font(.system(size: 13))
                    }
                    if index >= fields.count || field.speaks(fields[index].unit) { Expected(field: field, value: cursor == nil && index < fields.count ? fields[index].number : nil) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
                    .background(Theme.tray, in: RoundedRectangle(cornerRadius: 10))
            }
        }
        Chart {
            if let before {
                ForEach(Array(analysis.pair.enumerated()), id: \.offset) { rank, index in
                    ForEach(before.points) { point in
                        if let value = point.values.indices.contains(index) ? point.values[index] : nil {
                            LineMark(x: .value("Temps", point.time), y: .value("Valeur", value), series: .value("Champ", "Avant, " + analysis.fields[index].title))
                                .foregroundStyle(Self.colors[rank].opacity(0.45)).lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 4]))
                        }
                    }
                }
            }
            ForEach(Array(marks.enumerated()), id: \.offset) { index, time in
                RuleMark(x: .value("Repère", time)).foregroundStyle(Theme.steel).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .annotation(position: .topTrailing, spacing: 2) { Text(verbatim: "\(index + 1)").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.steel) }
            }
            ForEach(Array(analysis.pair.enumerated()), id: \.offset) { rank, index in
                ForEach(curve) { point in
                    if let value = point.values.indices.contains(index) ? point.values[index] : nil {
                        LineMark(x: .value("Temps", point.time), y: .value("Valeur", value), series: .value("Champ", analysis.fields[index].title))
                            .foregroundStyle(Self.colors[rank]).lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round))
                    }
                }
            }
            if let cursor, let shown {
                RuleMark(x: .value("Instant", cursor)).foregroundStyle(Theme.ink.opacity(0.4)).lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top) { Text(shown.time.formatted(.number.precision(.fractionLength(1))) + " s").font(.system(size: 11, weight: .semibold)) }
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis { AxisMarks { AxisGridLine().foregroundStyle(Theme.edge); AxisValueLabel(format: Decimal.FormatStyle.number) } }
        .chartXSelection(value: $cursor)
        .frame(height: 230)
        .accessibilityLabel("Courbes de l’analyse " + analysis.title)
    }

    private var history: some View {
        Section("Mesures gardées") {
            VStack(spacing: 2) {
                ForEach(saved) { item in
                    HStack(spacing: 0) {
                        Row(title: item.date.moment, detail: peak(item), symbol: before?.id == item.id ? "checkmark.circle.fill" : "waveform.path", chevron: false) {
                            withAnimation(Theme.motion) { before = before?.id == item.id ? nil : item }
                        } trailing: { Text(before?.id == item.id ? "Affichée" : "Comparer") }
                        Button("Supprimer cette mesure", systemImage: "trash") {
                            withAnimation(Theme.motion) { if before?.id == item.id { before = nil }; w.discard(item) }
                        }.buttonStyle(RoundButton())
                    }
                }
            }.padding(.horizontal, -12)
            if before != nil {
                Text("La mesure gardée est en pointillé, celle du jour en trait plein.").font(.system(size: 13)).foregroundStyle(Theme.steel)
            }
        }
    }
    private func peak(_ item: Capture) -> String {
        "Maximum " + analysis.pair.compactMap { index in
            guard item.peak.indices.contains(index), let value = item.peak[index] else { return nil }
            return value.formatted(.number.precision(.fractionLength(abs(value) < 10 ? 2 : 0)).locale(fr)) + " " + item.units[index]
        }.joined(separator: ", ")
    }
    private func mark() {
        guard let time = points.last?.time, marks.last != time else { return }
        withAnimation(Theme.motion) { marks.append(time) }
    }
    private func keep() {
        w.keep(Capture(analysis: analysis.id, identity: w.unit?.identity ?? "", demo: w.demo, units: fields.map(\.unit), points: Capture.thin(points), marks: marks))
        withAnimation(Theme.motion) { kept = true }
    }

    private func text(_ index: Int) -> String {
        if cursor != nil, let value = shown?.values.indices.contains(index) == true ? shown?.values[index] : nil {
            return value.formatted(.number.precision(.fractionLength(abs(value) < 10 ? 2 : 0)).locale(fr))
        }
        return index < fields.count ? fields[index].text : "–"
    }

    private func measure() async {
        let start = ContinuousClock.now
        let number = analysis.group
        while !Task.isCancelled {
            do {
                let next = try await w.ask { try $0.group(number) }
                guard !Task.isCancelled else { return }
                fields = next
                points.append(Point(id: (points.last?.id ?? -1) + 1, time: start.duration(to: .now) / .seconds(1), values: next.map(\.number)))
                // Ten minutes at most, a longer look belongs to a drive.
                if points.count > 3_000 { points.removeFirst(500) }
            } catch is CancellationError { return } catch is Elsewhere { return } catch {
                refused = w.unit != nil
                running = false
                return
            }
            try? await Task.sleep(for: .milliseconds(80))
        }
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Analyse-\(analysis.id)\(w.demo ? "-demo" : "").csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        // A mark belongs to the reading closest to it.
        let marked = Dictionary(marks.enumerated().compactMap { index, time in Capture.closest(points, to: time).map { ($0.id, index + 1) } }, uniquingKeysWith: { first, _ in first })
        let head = "secondes," + zip(analysis.fields, fields).map { $0.title + ($1.unit.isEmpty ? "" : " (\($1.unit))") }.joined(separator: ",") + ",repère"
        let rows = points.map { point in
            ([point.time] + point.values.map { $0 ?? .nan }).map { $0.isNaN ? "" : String(format: "%.3f", $0) }.joined(separator: ",") + "," + (marked[point.id].map(String.init) ?? "")
        }
        do { try ([head] + rows).joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8); w.say("Mesure exportée") }
        catch { w.error = error.localizedDescription }
    }
}
