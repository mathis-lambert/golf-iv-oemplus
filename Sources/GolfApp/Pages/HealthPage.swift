import Charts
import GolfCore
import SwiftUI

extension Workshop {
    /// Readings of the present source only: the demonstration car never fills the health of the real one.
    var checks: [(date: Date, report: OBDReport)] { reports.filter { ($0.mode == .simulation) == demo }.compactMap { item in item.check.map { (item.date, $0) } } }
    func trends(_ trips: [DriveRun]) -> [Trend] {
        Trend.all(captures: captures.filter { $0.demo == demo }, analyses: analyses, checks: checks, trips: trips)
    }
    /// Latest trips, read away from the interface.
    func recentTrips(_ count: Int = 24) async -> [DriveRun] {
        let files = drive.headers.filter { ($0.simulation != nil) == demo }.sorted { $0.start > $1.start }.prefix(count)
            .map { DriveArchive(directory: Archive.directory.appending(path: "roulages")).url($0.id) }
        return await Task.detached { files.compactMap { try? DriveArchive.read(file: $0) } }.value
    }
    /// Days when something was repaired, to read a curve against them.
    var works: [Date] { repairs.flatMap { $0.earlier + [$0.done].compactMap(\.self) }.map(\.date) }
}

struct HealthPage: View {
    @Bindable var w: Workshop
    @State private var trips = [DriveRun]()
    @State private var read = false
    var body: some View {
        let list = w.trends(trips)
        Page {
            if w.demo { Notice("Valeurs de la voiture de démo.") }
            if list.isEmpty, read {
                Text("Rien à suivre pour l’instant").font(.display(26))
                Text("Chaque courbe vient d’une vraie lecture. Voici ce qui les nourrit :").font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 2) {
                    Row("Contrôle du moteur", "Batterie et alternateur, contact mis puis moteur tournant", symbol: "engine.combustion") { w.path = [.diagnostic, .checkup] }
                    Row("Analyses", "Garde une mesure de turbo, d’air ou d’équilibre", symbol: "waveform.path.ecg") { w.path = [.analyses] }
                    Row("Trajets", "Température en roulant", symbol: "steeringwheel") { w.path = [.drive] }
                }.padding(.horizontal, -12)
            }
            ForEach(list) { TrendCard(trend: $0, works: w.works) }
            if !list.isEmpty {
                Text("Les traits verticaux marquent tes réparations. Les plages sont des repères courants ou viennent du manuel de ton moteur. L’app ne calcule pas de note globale.")
                    .font(.system(size: 13)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
            }
        }
        .task(id: w.demo) { trips = await w.recentTrips(); read = true }
    }
}

struct TrendCard: View {
    let trend: Trend
    let works: [Date]
    private var span: ClosedRange<Date> {
        let first = trend.points.first?.date ?? .now, last = trend.points.last?.date ?? .now
        let room = max(43_200, last.timeIntervalSince(first) * 0.06)
        return first.addingTimeInterval(-room)...last.addingTimeInterval(room)
    }
    static func text(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(abs(value) < 20 ? 1 : 0)).locale(fr)) }
    var body: some View {
        if let last = trend.points.last {
            let fits = trend.fits(last.value)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(trend.title).font(.system(size: 15, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Text(Self.text(last.value)).font(.figure(26)).monospacedDigit()
                    Text(trend.unit).font(.system(size: 12, weight: .medium))
                }
                if trend.points.count > 1 { chart }
                HStack(spacing: 6) {
                    if let fits { Circle().fill(fits ? Theme.green : Theme.amber).frame(width: 8, height: 8) }
                    Text(line(last, fits)).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                }
                if fits == false || trend.low == nil && trend.high == nil { Text(trend.advice).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true) }
                Text(trend.source + ", " + plural(trend.points.count, "relevé")).font(.system(size: 12)).foregroundStyle(Theme.steel)
            }.padding(14).background(Theme.tray, in: RoundedRectangle(cornerRadius: 12))
        }
    }
    private func line(_ last: Trend.Point, _ fits: Bool?) -> String {
        var words = ["Le " + last.date.day]
        if let fits { words.append(fits ? "dans la plage habituelle" : "hors de la plage habituelle") }
        if let drift = trend.drift { words.append((drift >= 0 ? "+" : "") + Self.text(drift) + " " + trend.unit + " par rapport à l’habitude") }
        return words.joined(separator: ", ")
    }
    private var chart: some View {
        Chart {
            if let low = trend.low, let high = trend.high {
                RectangleMark(xStart: .value("Début", span.lowerBound), xEnd: .value("Fin", span.upperBound), yStart: .value("Bas", low), yEnd: .value("Haut", high))
                    .foregroundStyle(Theme.green.opacity(0.12))
            }
            ForEach(works.filter(span.contains), id: \.self) { RuleMark(x: .value("Réparation", $0)).foregroundStyle(Theme.steel).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3])) }
            ForEach(trend.points) { point in
                LineMark(x: .value("Date", point.date), y: .value(trend.title, point.value)).foregroundStyle(Theme.ink).lineStyle(StrokeStyle(lineWidth: 2))
                PointMark(x: .value("Date", point.date), y: .value(trend.title, point.value)).foregroundStyle(trend.fits(point.value) == false ? Theme.amber : Theme.ink).symbolSize(34)
            }
        }
        .chartYScale(domain: .automatic(includesZero: false)).chartXScale(domain: span)
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 3)) { AxisValueLabel(format: .dateTime.day().month(.abbreviated).locale(fr)) } }
        .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { AxisGridLine().foregroundStyle(Theme.edge); AxisValueLabel() } }
        .frame(height: 96).accessibilityLabel(trend.title + ", " + plural(trend.points.count, "relevé"))
    }
}

/// The last readings before a repair next to the first ones after it.
struct BeforeAfter: View {
    @Bindable var w: Workshop
    let repair: Repair
    private struct Line: Identifiable { let id: String; let title, before, after: String; let good: Bool? }

    private func lines(_ date: Date) -> [Line] {
        let module = repair.module, demo = w.demo
        let reports = w.reports.filter { ($0.mode == .simulation) == demo && $0.erased != true && $0.readings.contains { $0.codes != nil && (module == nil || $0.address == module) } }
        // After the work, an old fault stays in memory until it is erased: the reading that counts comes after that.
        let cleared = w.reports.filter { ($0.mode == .simulation) == demo && $0.erased == true && $0.date > date }.map(\.date).min()
        let around = Around(reports.filter { $0.date <= date || ($0.leaving != true && $0.date > cleared ?? date) }, of: date) { $0.date }
        func faults(_ report: Report?) -> Int? { report.map { $0.faults.filter { module == nil || $0.module.id == module }.count } }
        var list = [Line]()
        if around.before != nil || around.after != nil {
            let a = faults(around.before), b = faults(around.after)
            list.append(.init(id: "faults", title: module.flatMap { id in Module.allCases.first { $0.id == id }?.title }.map { "Défauts, " + $0.lowercased() } ?? "Défauts lus",
                              before: a.map(String.init) ?? "–", after: b.map(String.init) ?? "À relire", good: b.flatMap { b in a.map { b < $0 || b == 0 } }))
        }
        for trend in w.trends([]) {
            let pair = Around(trend.points, of: date) { $0.date }
            guard let a = pair.before, let b = pair.after else { continue }
            list.append(.init(id: trend.id, title: trend.title, before: TrendCard.text(a.value) + " " + trend.unit, after: TrendCard.text(b.value) + " " + trend.unit, good: trend.fits(b.value)))
        }
        return list
    }
    var body: some View {
        if let date = repair.done?.date {
            let list = lines(date)
            Section("Avant et après") {
                if list.isEmpty {
                    Text("Relance un scan ou refais une analyse : l’app mettra les valeurs d’avant et d’après côte à côte.").font(.system(size: 13)).foregroundStyle(Theme.steel).fixedSize(horizontal: false, vertical: true)
                } else {
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 10) {
                        GridRow { Text(""); Text("Avant"); Text("Après") }.font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.steel)
                        ForEach(list) { line in
                            GridRow {
                                Text(line.title).font(.system(size: 14)).frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
                                Text(line.before).font(.figure(17)).foregroundStyle(Theme.steel)
                                Text(line.after).font(.figure(17)).foregroundStyle(line.good == nil ? Theme.ink : line.good == true ? Theme.green : Theme.amber)
                            }
                        }
                    }
                }
            }
        }
    }
}
