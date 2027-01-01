import Foundation

/// One quantity followed over the months, only from what the car really answered.
public struct Trend: Identifiable, Sendable {
    public struct Point: Identifiable, Sendable, Equatable {
        public let date: Date
        public let value: Double
        public var id: Date { date }
        public init(date: Date, value: Double) { self.date = date; self.value = value }
    }
    public let id: String
    public let title: String
    public let unit: String
    /// How the value is obtained.
    public let source: String
    /// What to do when it leaves its range.
    public let advice: String
    /// Usual values. Absent when no published source gives any.
    public let low, high: Double?
    public let points: [Point]

    public init(_ id: String, _ title: String, _ unit: String, low: Double? = nil, high: Double? = nil, source: String, advice: String, points: [Point]) {
        self.id = id
        self.title = title
        self.unit = unit
        self.low = low
        self.high = high
        self.source = source
        self.advice = advice
        self.points = points.sorted { $0.date < $1.date }
    }

    public func fits(_ value: Double) -> Bool? {
        low == nil && high == nil ? nil : value >= (low ?? -.infinity) && value <= (high ?? .infinity)
    }
    /// Latest value against the usual one before it. Two readings are not a trend.
    public var drift: Double? {
        guard points.count >= 3, let last = points.last else { return nil }
        return last.value - median(points.dropLast().map(\.value))
    }

    /// Everything that can be drawn from the records of one car.
    public static func all(captures: [Capture], analyses: [Analysis], checks: [(date: Date, report: OBDReport)], trips: [DriveRun]) -> [Trend] {
        func volts(_ running: Bool) -> [Point] {
            checks.compactMap { check in
                guard let value = check.report.voltage ?? check.report.values[.moduleVoltage], let rpm = check.report.values[.rpm], (rpm >= 300) == running else { return nil }
                return Point(date: check.date, value: value)
            }
        }
        func from(_ id: String, _ reduce: (Capture, Analysis) -> Double?) -> [Point] {
            guard let analysis = analyses.first(where: { $0.id == id }) else { return [] }
            return captures.filter { capture in
                capture.analysis == id && analysis.pair.allSatisfy { index in capture.units.at(index).map(analysis.fields[index].speaks) ?? true }
            }.compactMap { capture in reduce(capture, analysis).map { Point(date: capture.date, value: $0) } }
        }
        func field(_ id: String, _ rank: Int = 0) -> UnitLabels.Field? {
            analyses.first { $0.id == id }.flatMap { $0.pair.indices.contains(rank) ? $0.fields[$0.pair[rank]] : nil }
        }
        let rest = "Contrôle du moteur, contact mis", kept = "Mesures gardées dans Analyse"
        var list = [
            Trend("rest", "Batterie, contact mis", "V", source: rest,
                  advice: "Le contact et le préchauffage tirent déjà sur la batterie : compare des relevés faits dans les mêmes conditions. Une baisse régulière annonce sa fin.", points: volts(false)),
            Trend("charge", "Charge de l’alternateur", "V", low: 13.3, high: 14.8, source: "Contrôle du moteur, moteur tournant",
                  advice: "Hors de cette plage, contrôle la courroie, les masses et le régulateur.", points: volts(true)),
            Trend("coolant", "Liquide de refroidissement en roulant", "°C", low: 80, high: 105, source: "Trajets de plus de dix minutes",
                  advice: "Plus bas, le thermostat reste sans doute ouvert. Plus haut, arrête-toi et laisse refroidir.",
                  points: trips.compactMap { trip in
                      let warm = trip.samples.filter { $0.second >= 600 && ($0[.speed] ?? 0) > 30 }.compactMap { $0[.coolant] }
                      return warm.count < 60 ? nil : Point(date: trip.header.start, value: median(warm))
                  }),
            Trend("boost", "Écart de pression de turbo", "%", source: kept,
                  advice: "Plus l’écart grandit, plus le turbo peine à suivre : durites, dépression, géométrie ou décharge.",
                  points: from("boost") { capture, analysis in
                      guard analysis.pair.count >= 2 else { return nil }
                      let asked = capture.values(of: analysis.pair[0]).max() ?? 0
                      let gaps = capture.points.compactMap { point -> Double? in
                          guard let want = point.values.at(analysis.pair[0]), let got = point.values.at(analysis.pair[1]), want >= asked * 0.7, want > 0 else { return nil }
                          return abs(got - want) / want * 100
                      }
                      return gaps.count < 5 ? nil : gaps.reduce(0, +) / Double(gaps.count)
                  }),
            Trend("air", "Air mesuré à haut régime", field("air", 1)?.unit ?? "mg/coup", source: kept,
                  advice: "Une baisse d’une mesure à l’autre annonce un débitmètre fatigué, une fuite ou un filtre bouché.",
                  points: from("air") { capture, analysis in
                      guard analysis.pair.count >= 2 else { return nil }
                      return capture.points.filter { ($0.values.at(0) ?? 0) >= 2_800 }.compactMap { $0.values.at(analysis.pair[1]) }.max()
                  }),
            Trend("idle", "Plus forte correction d’un cylindre", field("idle")?.unit ?? "mg/coup", low: field("idle")?.high.map { _ in 0 }, high: field("idle")?.high, source: kept,
                  advice: "Un seul cylindre qui s’écarte : contrôle son injecteur, puis la compression.",
                  points: from("idle") { capture, analysis in
                      analysis.pair.map { capture.values(of: $0) }.filter { !$0.isEmpty }.map { abs($0.reduce(0, +) / Double($0.count)) }.max()
                  }),
            Trend("knock", "Plus fort retrait d’avance", field("knock")?.unit ?? "°", low: field("knock")?.high.map { _ in 0 }, high: field("knock")?.high, source: kept,
                  advice: "Un carburant à indice plus élevé qui fait baisser cette valeur montre un cliquetis réel.",
                  points: from("knock") { capture, analysis in analysis.pair.flatMap { capture.values(of: $0) }.max() }),
            Trend("misfire", "Ratés comptés", "", low: field("misfire")?.high.map { _ in 0 }, high: field("misfire")?.high, source: kept,
                  advice: "Contrôle bougies, bobines et injecteurs avant que le catalyseur ne souffre.",
                  points: from("misfire") { capture, analysis in analysis.pair.flatMap { capture.values(of: $0) }.max() }),
        ]
        for (rank, name) in [(0, "Mélange appris au ralenti"), (1, "Mélange appris en charge")] {
            let known = field("mixture", rank)
            list.append(Trend("mixture\(rank)", name, known.map { $0.unit ?? "" } ?? "%", low: known?.low, high: known?.high, source: kept,
                              advice: known != nil && known?.unit == nil ? "Autour de 1. Au-dessus, le moteur manque d’essence ou prend de l’air. En dessous, il en reçoit trop." : "Positif et qui monte : le moteur manque d’essence ou prend de l’air. Négatif et qui baisse : il en reçoit trop.",
                              points: from("mixture") { capture, analysis in
                                  let values = analysis.pair.at(rank).map { capture.values(of: $0) } ?? []
                                  return values.isEmpty ? nil : median(values)
                              }))
        }
        return list.filter { !$0.points.isEmpty }
    }
}

func median(_ values: [Double]) -> Double {
    let sorted = values.sorted()
    guard !sorted.isEmpty else { return .nan }
    return sorted.count.isMultiple(of: 2) ? (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2 : sorted[sorted.count / 2]
}

extension Array {
    func at(_ index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
extension Array where Element == Double? {
    func at(_ index: Int) -> Double? { indices.contains(index) ? self[index] : nil }
}

/// What changed around a repair: the last reading before it and the first one after.
public struct Around<Item> {
    public let before, after: Item?
    public init(_ items: [Item], of date: Date, by moment: (Item) -> Date) {
        before = items.filter { moment($0) < date }.max { moment($0) < moment($1) }
        after = items.filter { moment($0) > date }.min { moment($0) < moment($1) }
    }
}
