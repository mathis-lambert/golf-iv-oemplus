import Foundation

/// A rectangle of cells.
public struct CellRange: Hashable, Sendable {
    public let rows: ClosedRange<Int>
    public let columns: ClosedRange<Int>
    public init(rows: ClosedRange<Int>, columns: ClosedRange<Int>) {
        self.rows = rows
        self.columns = columns
    }
    public init(_ cell: MapCell) { self.init(rows: cell.row...cell.row, columns: cell.column...cell.column) }
    /// Rectangle between two corners, in any order.
    public init(from a: MapCell, to b: MapCell) {
        self.init(
            rows: min(a.row, b.row)...max(a.row, b.row), columns: min(a.column, b.column)...max(a.column, b.column))
    }
    public init(all map: CalibrationMap) { self.init(rows: 0...map.rowCount - 1, columns: 0...map.columnCount - 1) }
    public var cells: [MapCell] { rows.flatMap { row in columns.map { MapCell(row: row, column: $0) } } }
    public func contains(_ cell: MapCell) -> Bool { rows.contains(cell.row) && columns.contains(cell.column) }
}

/// What to do with the selected cells, in physical units.
public enum CellOperation: Hashable, Sendable {
    case set(Double)
    case add(Double)
    /// +5 raises by five percent.
    case percent(Double)
    /// Straight line between the left and right edges of each row.
    case interpolateRows
    /// Straight line between the top and bottom edges of each column.
    case interpolateColumns
    /// Surface between the four corners.
    case interpolateSurface
    /// Moves each cell toward the mean of its neighbours, from 0 to 1.
    case smooth(Double)
    case reset

    public var title: String {
        switch self {
        case .set: "Fixer"
        case .add: "Ajouter"
        case .percent: "Pourcentage"
        case .interpolateRows: "Interpoler les lignes"
        case .interpolateColumns: "Interpoler les colonnes"
        case .interpolateSurface: "Interpoler la surface"
        case .smooth: "Lisser"
        case .reset: "Remettre à l’origine"
        }
    }
}

public enum EditError: Error, Equatable, Sendable, LocalizedError {
    case locked(String)
    case outside
    case unchanged
    case outOfRange(String)
    case tooSmall
    case differentAxes(String)

    public var errorDescription: String? {
        switch self {
        case .locked(let reason): reason
        case .outside: "La sélection sort de la carte."
        case .unchanged: "Cette opération ne change aucune valeur."
        case .outOfRange(let text): text
        case .tooSmall: "Sélectionne au moins trois cases dans le sens de l’interpolation."
        case .differentAxes(let title): "\(title) utilise d’autres axes pour cette carte. Modifie chaque bloc séparément."
        }
    }
}

/// Work in progress on an original that never changes. A value: copy it freely.
public struct Draft: Sendable {
    struct Step: Sendable {
        let title: String
        /// Address, value before, value after.
        let changes: [CellChange]
    }

    public let original: Calibration
    /// Original plus the current changes. Checksums are only fixed on export.
    public private(set) var firmware: Firmware
    private var cells: [Int: Int16] = [:]
    private var done: [Step] = []
    private var undone: [Step] = []

    public init(_ original: Calibration) {
        self.original = original
        firmware = original.firmware
    }
    /// Reopens a stored revision.
    public init(_ original: Calibration, revision: Revision, of project: Project) throws(ProjectError) {
        self.original = original
        firmware = try project.replay(revision, on: original)
        for change in revision.changes where change.new != change.old { cells[change.address] = change.new }
    }

    /// Cells that differ from the original, by address.
    public var changes: [CellChange] {
        cells.sorted { $0.key < $1.key }.map {
            CellChange(address: $0.key, old: original.firmware.signed($0.key), new: $0.value)
        }
    }
    public var hasChanges: Bool { !cells.isEmpty }
    public func changeCount(in map: CalibrationMap) -> Int { cells.keys.count { map.range.contains($0) } }
    public func value(_ map: CalibrationMap, _ cell: MapCell) -> Double {
        map.value(firmware, row: cell.row, column: cell.column)
    }

    public var undoTitle: String? { done.last?.title }
    public var redoTitle: String? { undone.last?.title }
    public mutating func undo() {
        guard let step = done.popLast() else { return }
        for change in step.changes { put(change.old, at: change.address) }
        undone.append(step)
    }
    public mutating func redo() {
        guard let step = undone.popLast() else { return }
        for change in step.changes { put(change.new, at: change.address) }
        done.append(step)
    }

    public func revision(name: String, note: String = "", parent: UUID? = nil, date: Date = Date()) -> Revision {
        Revision(name: name, date: date, note: note, parent: parent, changes: changes)
    }

    /// Applies one operation. With `allBlocks`, the same map changes in every used block. All or nothing.
    public mutating func apply(
        _ operation: CellOperation, to map: CalibrationMap, _ selection: CellRange, allBlocks: Bool = false
    ) throws(EditError) {
        var targets = [map]
        if allBlocks {
            for twin in original.twins(of: map) {
                if twin.relation == .differentAxes { throw .differentAxes("Le bloc \(twin.map.block)") }
                targets.append(twin.map)
            }
        }
        var written: [CellChange] = []
        for target in targets {
            try check(target, selection)
            written += try results(operation, target, selection)
        }
        try commit("\(operation.title) : \(map.title)", written)
    }

    /// Puts one map, or everything, back to the original.
    public mutating func reset(_ map: CalibrationMap? = nil) throws(EditError) {
        let written = changes.filter { map?.range.contains($0.address) ?? true }
            .map { CellChange(address: $0.address, old: $0.new, new: $0.old) }
        try commit("Remettre à l’origine : \(map?.title ?? "tout le projet")", written)
    }

    private func check(_ map: CalibrationMap, _ selection: CellRange) throws(EditError) {
        guard original.map(at: map.address) == map else { throw .outside }
        if let reason = original.lock(of: map) { throw .locked(reason) }
        guard selection.rows.lowerBound >= 0, selection.columns.lowerBound >= 0,
            selection.rows.upperBound < map.rowCount, selection.columns.upperBound < map.columnCount
        else { throw .outside }
    }

    private mutating func put(_ value: Int16, at address: Int) {
        firmware.write(value, at: address)
        cells[address] = value == original.firmware.signed(address) ? nil : value
    }

    private mutating func commit(_ title: String, _ written: [CellChange]) throws(EditError) {
        let changes = written.filter { $0.old != $0.new }
        if changes.isEmpty { throw .unchanged }
        for change in changes { put(change.new, at: change.address) }
        done.append(Step(title: title, changes: changes))
        undone = []
    }

    private func results(
        _ operation: CellOperation, _ map: CalibrationMap, _ selection: CellRange
    ) throws(EditError) -> [CellChange] {
        let rows = selection.rows
        let columns = selection.columns
        switch operation {
        case .interpolateRows where columns.count < 3, .interpolateColumns where rows.count < 3: throw .tooSmall
        case .interpolateSurface where columns.count < 2 || rows.count < 2 || columns.count + rows.count < 5: throw .tooSmall
        default: break
        }
        func value(_ row: Int, _ column: Int) -> Double { map.value(firmware, row: row, column: column) }
        // Position between two breakpoints, so that uneven axes stay straight.
        func ratio(_ axis: MapAxis?, _ range: ClosedRange<Int>, _ index: Int) -> Double {
            guard let values = axis?.values, values[range.upperBound] != values[range.lowerBound] else { return 0 }
            return (values[index] - values[range.lowerBound]) / (values[range.upperBound] - values[range.lowerBound])
        }
        func blend(_ a: Double, _ b: Double, _ ratio: Double) -> Double { a + (b - a) * ratio }

        var written: [CellChange] = []
        for cell in selection.cells {
            let (row, column) = (cell.row, cell.column)
            let address = map.address(row: row, column: column)
            let old = firmware.signed(address)
            let current = value(row, column)
            let across = ratio(map.columns, columns, column)
            let down = ratio(map.rows, rows, row)
            let target: Double
            switch operation {
            case .set(let value): target = value
            case .add(let value): target = current + value
            case .percent(let value): target = current * (1 + value / 100)
            case .interpolateRows:
                target = blend(value(row, columns.lowerBound), value(row, columns.upperBound), across)
            case .interpolateColumns:
                target = blend(value(rows.lowerBound, column), value(rows.upperBound, column), down)
            case .interpolateSurface:
                target = blend(
                    blend(value(rows.lowerBound, columns.lowerBound), value(rows.lowerBound, columns.upperBound), across),
                    blend(value(rows.upperBound, columns.lowerBound), value(rows.upperBound, columns.upperBound), across), down)
            case .smooth(let strength):
                let around = [(-1, 0), (1, 0), (0, -1), (0, 1)].map { (row + $0.0, column + $0.1) }
                    .filter { (0..<map.rowCount).contains($0.0) && (0..<map.columnCount).contains($0.1) }
                let mean = around.reduce(0) { $0 + value($1.0, $1.1) } / Double(max(around.count, 1))
                target = around.isEmpty ? current : blend(current, mean, min(max(strength.isFinite ? strength : 0, 0), 1))
            case .reset:
                written.append(.init(address: address, old: old, new: original.firmware.signed(address)))
                continue
            }
            // Keep the stored word when the value did not move.
            let new = target == current ? old : map.scale.raw(target)
            guard let new, new == original.firmware.signed(address) || map.accepts(new) else {
                let range = map.kind.plausible
                throw .outOfRange(
                    "\(target.isFinite ? map.scale.text(target) : "Cette valeur") est impossible dans « \(map.title) ». Reste entre \(map.scale.text(range.lowerBound)) et \(map.scale.text(range.upperBound)).")
            }
            written.append(.init(address: address, old: old, new: new))
        }
        return written
    }
}
