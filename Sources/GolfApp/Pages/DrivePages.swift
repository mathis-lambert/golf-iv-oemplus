import Charts
import GolfCore
import SwiftUI

struct TripsPage: View {
    @Bindable var w: Workshop
    var body: some View {
        if w.drive.headers.isEmpty && !w.drive.loading {
            Page {
                Text("Chaque trajet enregistré arrive ici, avec ses courbes et tes repères.").font(.system(size: 14))
                    .foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
                Button("Ouvrir les instruments") { w.path = [.drive, .live] }.buttonStyle(PlateButton(.main))
                Button("Importer un trajet") { w.drive.restore() }.buttonStyle(PlateButton())
            }
        } else {
            VStack(spacing: 0) {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        if w.drive.skipped > 0 { Notice(plural(w.drive.skipped, "fichier") + (w.drive.skipped > 1 ? " illisibles, laissés intacts." : " illisible, laissé intact."), .watch).padding(12) }
                        ForEach(w.drive.headers) { header in
                            Row(title: header.start.moment, symbol: "point.topleft.down.to.point.bottomright.curvepath") {
                                w.open(.trip(header.id))
                            } trailing: { if header.simulation != nil { Text("Démo") } }
                        }
                    }.padding(10)
                }
                Button("Importer un trajet") { w.drive.restore() }.buttonStyle(PlateButton(wide: true)).padding(16)
            }
        }
    }
}

/// The curve drives the instruments of the 3D car.
struct TripPage: View {
    @Bindable var w: Workshop
    let id: UUID
    @State private var signal = DriveSignal.speed
    @State private var cursor: Int?
    @State private var remove = false
    private var run: DriveRun? { w.drive.selected.flatMap { $0.header.id == id ? $0 : nil } }

    var body: some View {
        Page {
            if let run {
                let point = at(run)
                Text(run.header.start.moment + " · " + clock(run.samples.last?.second ?? 0) + (run.header.simulation != nil ? " · voiture de démo" : ""))
                    .font(.system(size: 14)).foregroundStyle(Theme.steel)
                if !run.complete { Notice("Ce trajet s’est interrompu avant la fin. Les mesures reçues sont là.", .watch) }
                TripSummaryCard(run: run)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(signals(run), id: \.self) { item in
                        Button { withAnimation(Theme.motion) { signal = item } } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.75)
                                    .foregroundStyle(signal == item ? .white.opacity(0.85) : Theme.steel)
                                HStack(alignment: .firstTextBaseline, spacing: 4) {
                                    Text(text(point?[item], item)).font(.figure(22)).monospacedDigit()
                                    Text(item.unit).font(.system(size: 11))
                                }
                            }.padding(10).frame(maxWidth: .infinity, alignment: .leading)
                                .foregroundStyle(signal == item ? .white : Theme.ink)
                                .background(signal == item ? Theme.indigo : Theme.tray, in: RoundedRectangle(cornerRadius: 9)).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(signal == item ? .isSelected : [])
                    }
                }
                chart(run)
                if let stats = DriveStatistics(run.samples, signal: signal) {
                    HStack {
                        figure("Minimum", stats.minimum)
                        figure("Moyenne", stats.mean)
                        figure("Maximum", stats.maximum)
                        Button("Voir le pic") { move(to: stats.peakAt, run) }.buttonStyle(PlateButton())
                    }
                }
                if !run.marks.isEmpty {
                    Section("Repères") {
                        ForEach(run.marks.sorted { $0.key < $1.key }, id: \.key) { second, label in
                            Row(title: label, symbol: "flag.fill", chevron: false) { move(to: second, run) } trailing: { Text(clock(second)) }
                        }
                    }
                }
            } else if w.drive.loading {
                ProgressView("Lecture du trajet").controlSize(.small)
            } else {
                Notice("Ce trajet ne peut pas être lu.", .fault)
            }
        } footer: {
            Button("Supprimer") { remove = true }.buttonStyle(PlateButton()).disabled(w.drive.busy)
            Button("Exporter en CSV") { if let run { w.drive.export(run, csv: true) } }.buttonStyle(PlateButton(.main, wide: true)).disabled(run == nil || w.drive.busy)
            Menu("Autre format") { Button("Fichier d’origine, réimportable") { if let run { w.drive.export(run, csv: false) } } }
                .menuStyle(.borderlessButton).fixedSize().disabled(run == nil)
        }
        .task(id: w.drive.loading) {
            if run == nil, !w.drive.busy, let header = w.drive.headers.first(where: { $0.id == id }) { w.drive.select(header) }
            if let run, let point = at(run) { show(point) }
        }
        .onChange(of: cursor) { if let run, let point = at(run) { show(point) } }
        .confirmationDialog("Supprimer ce trajet ?", isPresented: $remove) {
            Button("Supprimer", role: .destructive) { w.back(); w.drive.discard(id) }
        } message: { Text("Le fichier part à la corbeille du Mac.") }
    }

    private func signals(_ run: DriveRun) -> [DriveSignal] { DriveSignal.allCases.filter { item in run.samples.contains { $0[item] != nil } } }
    private func at(_ run: DriveRun) -> DriveSample? {
        guard let cursor else { return run.samples.last }
        return run.samples.min { abs($0.second - cursor) < abs($1.second - cursor) }
    }
    private func text(_ value: Double?, _ signal: DriveSignal) -> String {
        value?.formatted(.number.precision(.fractionLength(signal.decimalPlaces)).locale(fr)) ?? "–"
    }
    private func figure(_ title: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 12)).foregroundStyle(Theme.steel)
            Text(text(value, signal)).font(.figure(22))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private func move(to second: Int, _ run: DriveRun) { withAnimation(Theme.motion) { cursor = second } }
    private func show(_ point: DriveSample) {
        w.stage.needles = Sample(rpm: point[.rpm] ?? 0, speed: point[.speed] ?? 0, coolant: point[.coolant] ?? 50)
    }
    private func chart(_ run: DriveRun) -> some View {
        Chart {
            ForEach(run.envelope(signal, pixels: 500)) { point in
                if let value = point[signal] {
                    LineMark(x: .value("Seconde", point.second), y: .value(signal.title, value))
                        .foregroundStyle(Theme.indigo).lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round))
                }
            }
            ForEach(run.marks.sorted { $0.key < $1.key }, id: \.key) { second, _ in
                RuleMark(x: .value("Seconde", second)).foregroundStyle(Theme.amber.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3]))
            }
            if let cursor {
                RuleMark(x: .value("Seconde", cursor)).foregroundStyle(Theme.red)
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) { Text(clock(cursor)).font(.system(size: 11, weight: .semibold)) }
            }
        }
        .chartXScale(domain: 0...max(1, run.samples.last?.second ?? 1))
        .chartYScale(domain: .automatic(includesZero: signal == .speed || signal == .rpm))
        .chartXAxis { AxisMarks { value in AxisGridLine().foregroundStyle(Theme.edge); AxisValueLabel { Text(clock(value.as(Int.self) ?? 0)) } } }
        .chartXSelection(value: $cursor).frame(height: 210).accessibilityLabel("Courbe " + signal.title)
    }
}
