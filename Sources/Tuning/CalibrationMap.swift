import Foundation

/// Breakpoints of a map. Never editable.
public struct MapAxis: Hashable, Sendable {
    /// Address of the identifier, followed by the length and the breakpoints.
    public let address: Int
    public let identifier: UInt16
    public let raw: [Int16]
    public let scale: MapScale

    public var count: Int { raw.count }
    public var values: [Double] { raw.map(scale.physical) }
    public var labels: [String] { values.map(scale.text) }
    var family: UInt8 { UInt8(identifier >> 8) }
    var end: Int { address + 4 + 2 * raw.count }

    func rescaled(_ scale: MapScale) -> MapAxis {
        .init(address: address, identifier: identifier, raw: raw, scale: scale)
    }
}

public enum MapConfidence: Int, Comparable, Sendable {
    case none, doubtful, probable, certain
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    public var title: String {
        switch self {
        case .none: "Inconnue"
        case .doubtful: "Douteuse"
        case .probable: "Probable"
        case .certain: "Reconnue"
        }
    }
}

public struct MapCell: Hashable, Codable, Sendable {
    public let row: Int
    public let column: Int
    public init(row: Int, column: Int) {
        self.row = row
        self.column = column
    }
}

/// Where a map sits and what it means. Values stay in the firmware.
public struct CalibrationMap: Identifiable, Hashable, Sendable {
    /// The same map in every calibration block.
    public struct Key: Hashable, Sendable {
        public let kind: MapKind
        /// Rank among maps of the same kind, or relative address when unknown.
        public let index: Int
    }

    public let key: Key
    public let block: Int
    /// First cell.
    public let address: Int
    public let rows: MapAxis?
    public let columns: MapAxis?
    public let confidence: MapConfidence
    /// Water temperature for one start of injection map.
    public let temperature: Double?
    let doubt: String?

    public var id: Int { address }
    public var kind: MapKind { key.kind }
    public var rowCount: Int { rows?.count ?? 1 }
    public var columnCount: Int { columns?.count ?? 1 }
    public var cellCount: Int { rowCount * columnCount }
    public var range: Range<Int> { address..<address + cellCount * 2 }
    public var scale: MapScale { kind.value }
    public var purpose: String { kind.purpose }
    public var category: MapCategory { kind.category }

    public var title: String {
        switch kind {
        case .injectionDuration: "\(kind.title) \(key.index)"
        case .injectionStart: temperature.map { "\(kind.title) à \(MapScale.temperature.text($0))" } ?? kind.title
        default: key.index > 0 && kind != .unknown ? "\(kind.title) \(key.index + 1)" : kind.title
        }
    }
    /// Why this map is read-only, nil when it can be edited.
    public var lock: String? { kind.lock ?? doubt }

    public func address(row: Int, column: Int) -> Int { address + 2 * (row * columnCount + column) }
    public func cell(at address: Int) -> MapCell? {
        guard range.contains(address), (address - self.address) % 2 == 0 else { return nil }
        let position = (address - self.address) / 2
        return MapCell(row: position / columnCount, column: position % columnCount)
    }
    public func value(_ firmware: Firmware, row: Int, column: Int) -> Double {
        scale.physical(firmware.signed(address(row: row, column: column)))
    }
    /// Physical values, one array per row.
    public func values(in firmware: Firmware) -> [[Double]] {
        (0..<rowCount).map { row in (0..<columnCount).map { value(firmware, row: row, column: $0) } }
    }
    func raw(in firmware: Firmware) -> [Int16] {
        stride(from: range.lowerBound, to: range.upperBound, by: 2).map(firmware.signed)
    }
    /// « 1 900 tr/min, 50 mg/cp »
    public func position(of cell: MapCell) -> String {
        [rows.map { ($0, cell.row) }, columns.map { ($0, cell.column) }].compactMap { $0 }
            .filter { $0.0.raw.indices.contains($0.1) }
            .map { $0.0.scale.text($0.0.scale.physical($0.0.raw[$0.1])) }.joined(separator: ", ")
    }
    func sameAxes(as other: CalibrationMap) -> Bool {
        rows?.raw == other.rows?.raw && columns?.raw == other.columns?.raw
            && rows?.identifier == other.rows?.identifier && columns?.identifier == other.columns?.identifier
    }
}
