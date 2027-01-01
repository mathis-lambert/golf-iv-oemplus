import Foundation

/// Shape, identifiers and ranges expected for one kind of map.
struct MapSignature: Sendable {
    typealias Shape = (rows: Int, columns: Int)
    let kind: MapKind
    let shapes: [Shape]
    /// High bytes of both identifiers. Empty when no source gives them.
    var families: [(UInt8, UInt8)] = []
    /// Known for some versions only: a miss lowers the confidence instead of rejecting.
    var optional = false
    let rows: ClosedRange<Double>
    var columns: ClosedRange<Double> = -40_000...40_000
    /// Maximum of the second axis, to tell twins apart.
    var top: ClosedRange<Double> = -40_000...40_000
    /// First breakpoint of the first axis: zero for recirculation, never zero for the turbo duty.
    var zeroStart: Bool?
    var run: Int?
    var values: ClosedRange<Double>?

    private static let speeds = 0.0...6_500.0
    private static let quantities = 0.0...100.0
    private static let altitudes = 400.0...1_150.0
    private static let temperatures = -80.0...200.0

    static let all: [MapSignature] = [
        .init(kind: .driverWish, shapes: [(16, 8), (13, 11), (12, 10), (12, 9), (12, 8)], families: [(0xEC, 0xC0), (0xEA, 0xC0)],
              optional: true, rows: speeds, columns: 0...101, top: 90...101),
        .init(kind: .torqueLimiter, shapes: (20...25).map { (3, $0) }, rows: altitudes, columns: speeds, top: 4_000...6_500),
        .init(kind: .smokeLimiter, shapes: [(16, 13), (13, 16)], families: [(0xF9, 0xDA)], rows: speeds, columns: 0...2_000, top: 400...2_000),
        .init(kind: .smokeLimiter, shapes: [(16, 12)], families: [(0xEA, 0xDA)], rows: speeds, columns: 0...2_000, top: 400...2_000),
        .init(kind: .fuelByAir, shapes: [(16, 13), (13, 16)], families: [(0xEC, 0xDA)], rows: speeds, columns: 0...2_000, top: 400...2_000),
        .init(kind: .fuelByPressure, shapes: [(16, 13), (13, 16), (16, 10)], families: [(0xEC, 0xDA)], rows: speeds,
              columns: 0...3_999, top: 1_500...3_999),
        .init(kind: .boostTarget, shapes: [(16, 10), (14, 10)], families: [(0xEC, 0xC0), (0xEA, 0xC0)], rows: speeds,
              columns: quantities, top: 30...80, values: 700...3_200),
        .init(kind: .boostLimit, shapes: [(10, 10), (9, 10), (10, 9)], families: [(0xC0, 0xEC), (0xC0, 0xEA)], rows: altitudes,
              columns: speeds, top: 3_000...6_500, values: 700...3_200),
        .init(kind: .boostDuty, shapes: [(16, 13), (13, 16), (16, 11)], families: [(0xEC, 0xEA), (0xEC, 0xE9), (0xEA, 0xE8)],
              rows: speeds, columns: quantities, zeroStart: false),
        .init(kind: .recirculation, shapes: [(16, 13), (13, 16), (13, 15), (15, 13), (16, 12), (16, 11)],
              families: [(0xEC, 0xC0), (0xEC, 0xE9), (0xEA, 0xE8)], rows: speeds, columns: quantities, zeroStart: true),
        .init(kind: .injectionDuration,
              shapes: [(19, 15), (15, 19), (16, 15), (15, 16), (16, 14), (14, 16), (13, 15), (15, 13), (12, 15), (15, 12), (13, 10), (10, 13),
                       (11, 10), (10, 11), (10, 10), (9, 11), (11, 9), (9, 10), (10, 9), (10, 8), (8, 10)],
              families: [(0xC5, 0xEC), (0xC4, 0xEA), (0xC4, 0xEC)], rows: quantities, columns: speeds, top: 3_000...6_500),
        .init(kind: .injectionStart, shapes: [(16, 14), (16, 13)], families: [(0xEA, 0xE9)], optional: true, rows: speeds,
              columns: quantities, top: 30...100, run: 10),
        .init(kind: .injectionStartLimit, shapes: [(14, 11)], rows: speeds, columns: temperatures),
        .init(kind: .startFuel, shapes: [(9, 10), (9, 9), (8, 9)], families: [(0xEC, 0xC1)], rows: speeds, columns: temperatures),
        .init(kind: .fuelCorrection, shapes: [(9, 8)], families: [(0xEC, 0xC0)], rows: speeds, columns: quantities),
        .init(kind: .glow, shapes: [(2, 5)], rows: -40_000...40_000, columns: temperatures),
    ]

    private func shapeMatches(_ table: RawTable) -> Bool {
        shapes.contains { $0.rows == table.rows.count && $0.columns == table.columns?.count }
    }
    private func familyMatches(_ table: RawTable) -> Bool {
        families.contains { $0.0 == table.rows.family && $0.1 == table.columns?.family }
    }
    private func rangesMatch(_ table: RawTable, _ raw: [Int16]) -> Bool {
        guard let second = table.columns else { return false }
        let first = table.rows.raw.map(kind.axes.0.physical)
        let other = second.raw.map(kind.axes.1.physical)
        let accepted = values ?? kind.plausible
        return first.allSatisfy(rows.contains) && other.allSatisfy(columns.contains) && top.contains(other.max() ?? .nan)
            && raw.allSatisfy { accepted.contains(kind.value.physical($0)) }
    }

    static func recognize(_ table: RawTable, _ raw: [Int16]) -> (MapKind, MapConfidence) {
        guard let columns = table.columns else { return curve(table) }
        let low = (table.rows.identifier, columns.identifier)
        if low == (0xDA6C, 0xDA6A) { return (.boostByTemperature, .certain) }
        if low.0 & 0xFFF0 == 0xC1A0, low.1 & 0xFF00 == 0xEC00, (18...70).contains(table.bytes) {
            return (.fuelByTemperature, .probable)
        }
        var full: [(MapKind, MapConfidence)] = []
        var partial: Set<MapKind> = []
        for signature in all where signature.shapeMatches(table) {
            if let run = signature.run, run != table.run { continue }
            if let zero = signature.zeroStart, zero != (table.rows.raw.first == 0) { continue }
            let known = signature.familyMatches(table)
            guard known || signature.optional || signature.families.isEmpty else { continue }
            if signature.rangesMatch(table, raw) {
                full.append((signature.kind, known ? .certain : .probable))
            } else if known {
                partial.insert(signature.kind)
            }
        }
        if full.count > 1 { full = full.filter { $0.1 == .certain } }
        if full.count == 1 { return table.proven && table.strict ? full[0] : (full[0].0, .doubtful) }
        return partial.count == 1 && full.isEmpty ? (partial.first!, .doubtful) : (.unknown, .none)
    }

    private static func curve(_ table: RawTable) -> (MapKind, MapConfidence) {
        let identifier = table.rows.identifier
        let temperatures = table.rows.raw.map(MapScale.temperature.physical)
        switch table.rows.count {
        case 6 where identifier & 0xFFF0 == 0xECB0: return (.durationSelector, .certain)
        case 32: return (.airSensor, .probable)
        case 2 where [0xEBA2, 0xEBA4, 0xE9BC].contains(identifier): return (.pressureSensor, .certain)
        case 2 where table.rows.family == 0xC1 && temperatures.allSatisfy(Self.temperatures.contains): return (.idleSpeed, .probable)
        default: return (.unknown, .none)
        }
    }
}
