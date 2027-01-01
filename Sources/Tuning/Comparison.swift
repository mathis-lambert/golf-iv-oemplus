import Foundation

/// Differences between two files, map by map.
public struct Comparison: Sendable {
    public struct Cell: Hashable, Sendable {
        public let cell: MapCell
        public let before: Double
        public let after: Double
        public var gap: Double { after - before }
    }
    public struct MapChange: Identifiable, Sendable {
        public let map: CalibrationMap
        public let cells: [Cell]
        public var id: Int { map.id }
        public var largest: Cell? { cells.max { abs($0.gap) < abs($1.gap) } }
        public var mean: Double { cells.isEmpty ? 0 : cells.reduce(0) { $0 + $1.gap } / Double(cells.count) }
    }

    public let maps: [MapChange]
    /// Changed bytes that belong to checksums.
    public let checksums: [Range<Int>]
    /// Changed bytes inside the calibration, but in no known map.
    public let unexplained: [Range<Int>]
    /// Changed bytes in the program itself.
    public let program: [Range<Int>]
    /// Same part number and software on both sides.
    public let sameIdentity: Bool
    /// Same maps at the same places. When false, cell values may not be comparable.
    public let sameStructure: Bool

    public var isIdentical: Bool { maps.isEmpty && checksums.isEmpty && unexplained.isEmpty && program.isEmpty }
    public var warnings: [String] {
        var texts: [String] = []
        if !sameIdentity { texts.append("Les deux fichiers n’ont pas les mêmes références. Ne mets jamais le fichier d’une voiture dans une autre.") }
        if !sameStructure { texts.append("Les cartes ne sont pas rangées pareil : la comparaison case par case est indicative.") }
        if !program.isEmpty { texts.append("Le programme lui-même diffère sur \(Self.count(program)) octets.") }
        if !unexplained.isEmpty { texts.append("\(Self.count(unexplained)) octets diffèrent hors des cartes connues.") }
        return texts
    }

    public init(_ before: Calibration, _ after: Calibration) {
        self.init(before, after.firmware)
        self = .init(
            maps: maps, checksums: checksums, unexplained: unexplained, program: program,
            sameIdentity: before.identity.reference == after.identity.reference
                && before.identity.softwareNumber == after.identity.softwareNumber,
            sameStructure: before.maps == after.maps)
    }

    /// Same original, edited copy.
    public init(_ draft: Draft) { self.init(draft.original, draft.firmware) }

    private init(
        maps: [MapChange], checksums: [Range<Int>], unexplained: [Range<Int>], program: [Range<Int>], sameIdentity: Bool,
        sameStructure: Bool
    ) {
        self.maps = maps
        self.checksums = checksums
        self.unexplained = unexplained
        self.program = program
        self.sameIdentity = sameIdentity
        self.sameStructure = sameStructure
    }

    init(_ before: Calibration, _ after: Firmware) {
        let slots = before.checksum.best.variant.regions.map { $0.upperBound - 4..<$0.upperBound }
        var cells: [Int: Set<MapCell>] = [:]
        var checksums: [Range<Int>] = []
        var unexplained: [Range<Int>] = []
        var program: [Range<Int>] = []
        func add(_ address: Int, to list: inout [Range<Int>]) {
            if let last = list.last, last.upperBound == address {
                list[list.count - 1] = last.lowerBound..<address + 1
            } else {
                list.append(address..<address + 1)
            }
        }
        for address in before.firmware.differences(with: after).joined() {
            if let map = before.map(at: address), let cell = map.cell(at: address - (address - map.address) % 2) {
                cells[map.id, default: []].insert(cell)
            } else if slots.contains(where: { $0.contains(address) }) {
                add(address, to: &checksums)
            } else if before.blocks.contains(where: { $0.range.contains(address) }) {
                add(address, to: &unexplained)
            } else {
                add(address, to: &program)
            }
        }
        maps = before.maps.compactMap { map in
            cells[map.id].map { changed in
                MapChange(
                    map: map,
                    cells: changed.sorted { ($0.row, $0.column) < ($1.row, $1.column) }.map {
                        Cell(
                            cell: $0, before: map.value(before.firmware, row: $0.row, column: $0.column),
                            after: map.value(after, row: $0.row, column: $0.column))
                    })
            }
        }
        self.checksums = checksums
        self.unexplained = unexplained
        self.program = program
        sameIdentity = true
        sameStructure = true
    }

    static func count(_ ranges: [Range<Int>]) -> Int { ranges.reduce(0) { $0 + $1.count } }
}
