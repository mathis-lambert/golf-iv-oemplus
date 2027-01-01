import Foundation

/// Physical copy of a map, read between breakpoints like the control unit does.
struct Grid: Sendable {
    let rows: [Double]
    let columns: [Double]
    let values: [[Double]]

    init?(_ map: CalibrationMap?, in firmware: Firmware) {
        guard let map, let rows = map.rows else { return nil }
        self.rows = rows.values
        columns = map.columns?.values ?? [0]
        values = map.values(in: firmware)
    }

    var maximum: Double { values.lazy.compactMap { $0.max() }.max() ?? 0 }

    /// Held at the edges, never extrapolated.
    func value(_ row: Double, _ column: Double = 0) -> Double {
        let (r, s) = Self.locate(rows, row)
        let (c, t) = Self.locate(columns, column)
        let below = min(r + 1, rows.count - 1)
        let right = min(c + 1, columns.count - 1)
        let top = values[r][c] + (values[r][right] - values[r][c]) * t
        let bottom = values[below][c] + (values[below][right] - values[below][c]) * t
        return top + (bottom - top) * s
    }

    static func locate(_ axis: [Double], _ value: Double) -> (Int, Double) {
        guard axis.count > 1 else { return (0, 0) }
        let rising = axis[0] < axis[axis.count - 1]
        func before(_ a: Double, _ b: Double) -> Bool { rising ? a < b : a > b }
        if !before(axis[0], value) { return (0, 0) }
        for index in 1..<axis.count where !before(axis[index], value) {
            let span = axis[index] - axis[index - 1]
            return (index - 1, span == 0 ? 0 : (value - axis[index - 1]) / span)
        }
        return (axis.count - 1, 0)
    }
}
