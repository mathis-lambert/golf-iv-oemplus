import GolfCore
import SwiftUI

/// The trip in a few figures, at the top of its page.
struct TripSummaryCard: View {
    let run: DriveRun
    @State private var trip: TripSummary?

    private struct Item: Identifiable { let title: String, value: String, unit: String, symbol: String, tint: Color; var id: String { title } }
    private var items: [Item] {
        guard let trip else { return [] }
        func one(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(1)).locale(fr)) }
        var list = [Item]()
        if trip.measured > 0 { list.append(Item(title: "Distance calculée", value: one(trip.kilometres), unit: "km", symbol: "road.lanes", tint: Theme.indigo)) }
        if let top = trip.topSpeed { list.append(Item(title: "Vitesse max", value: "\(Int(top.rounded()))", unit: "km/h", symbol: "speedometer", tint: Theme.indigo)) }
        if let peak = trip.extremes[.pressure]?.upperBound { list.append(Item(title: "Pression max", value: DriveSignal.pressure.text(peak), unit: "bar", symbol: "fan", tint: Theme.red)) }
        if let warmup = trip.warmup { list.append(Item(title: "Chauffe à 70 °C", value: clock(warmup), unit: "", symbol: "thermometer.medium", tint: Theme.amber)) }
        if let best = trip.sprint.best { list.append(Item(title: "0 à 100 km/h", value: best.text, unit: "s ± \(Int(best.margin))", symbol: "stopwatch", tint: Theme.green)) }
        if let best = trip.overtake.best { list.append(Item(title: "80 à 120 km/h", value: best.text, unit: "s ± \(Int(best.margin))", symbol: "stopwatch", tint: Theme.green)) }
        return list
    }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .leading), count: 3), alignment: .leading, spacing: 14) {
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 1) {
                    Label(item.title, systemImage: item.symbol).labelStyle(Small(tint: item.tint))
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(item.value).font(.figure(28)).monospacedDigit()
                        Text(item.unit).font(.system(size: 12)).foregroundStyle(Theme.steel)
                    }.lineLimit(1)
                }.accessibilityElement(children: .combine)
            }
        }
        // Worked out once per trip, away from the drawing of the page.
        .task(id: run.header.id) { trip = await Task.detached { [samples = run.samples] in TripSummary(samples) }.value }
    }

    private struct Small: LabelStyle {
        let tint: Color
        func makeBody(configuration: LabelStyleConfiguration) -> some View {
            HStack(spacing: 5) {
                configuration.icon.foregroundStyle(tint)
                configuration.title.foregroundStyle(Theme.steel)
            }.font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
        }
    }
}
