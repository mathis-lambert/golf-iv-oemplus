import Foundation

/// One of the three sets of maps. The coding of the control unit picks the active one.
public struct CalibrationBlock: Identifiable, Hashable, Sendable {
    public enum Gearbox: String, Sendable {
        case manual, automatic
        public var title: String { self == .manual ? "Boîte manuelle" : "Boîte automatique" }
    }
    /// From 1 to 3, in file order.
    public let id: Int
    public let range: Range<Int>
    public let isUsed: Bool
    public let gearbox: Gearbox?
    /// Internal number, compared with the coding.
    public let number: Int?
    public var title: String { "Bloc \(id)" }
}

public struct MapTwin: Hashable, Sendable {
    public enum Relation: Sendable {
        case identical, differentValues
        /// Same map with other breakpoints: values cannot be copied.
        case differentAxes
    }
    public let map: CalibrationMap
    public let relation: Relation
}

/// Everything read from one file: markings, checksums, blocks and maps.
public struct Calibration: Sendable {
    public let firmware: Firmware
    public let sha256: String
    public let identity: FirmwareIdentity
    public let checksum: ChecksumReport
    public let blocks: [CalibrationBlock]
    /// Sorted by address.
    public let maps: [CalibrationMap]
    /// Reasons that make the whole file read-only. Empty when it can be edited.
    public let restrictions: [String]
    public var isEditable: Bool { restrictions.isEmpty }

    public init(_ data: Data) throws(FirmwareError) { self.init(try Firmware(data)) }

    public init(_ firmware: Firmware) {
        self.firmware = firmware
        sha256 = firmware.sha256
        identity = FirmwareIdentity(firmware)
        checksum = ChecksumReport(firmware)
        var restrictions = [identity.family.restriction, checksum.restriction].compactMap { $0 } + identity.conflicts
        guard identity.family == .edc15p else {
            blocks = []
            maps = []
            self.restrictions = restrictions
            return
        }
        let variant = checksum.best.variant
        let blocks = variant.bases.enumerated().map { Self.block(firmware, $0 + 1, base: $1, variant) }
        self.blocks = blocks
        let reserved = variant.regions.map { $0.upperBound - 4..<$0.upperBound }
        maps = blocks.filter(\.isUsed).flatMap { Self.maps(firmware, $0, reserved) }
        let structures = Dictionary(grouping: maps.filter { $0.kind != .unknown }, by: \.block)
        if structures.values.allSatisfy({ $0.allSatisfy { $0.lock != nil } }) {
            restrictions.append("Aucune carte modifiable n’a été reconnue avec certitude.")
        }
        let used = blocks.filter(\.isUsed).map(\.id)
        let shapes = Set(used.map { id in (structures[id] ?? []).map(Shape.init) })
        if shapes.count > 1 {
            restrictions.append("Les blocs de calibration n’ont pas tous la même structure. L’atelier ne peut pas garantir que les cartes sont bien repérées.")
        }
        self.restrictions = restrictions
    }

    private struct Shape: Hashable {
        let key: CalibrationMap.Key
        let rows, columns: Int
        let first, second: UInt16?
        init(_ map: CalibrationMap) {
            key = map.key
            rows = map.rowCount
            columns = map.columnCount
            first = map.rows?.identifier
            second = map.columns?.identifier
        }
    }

    private static func block(
        _ firmware: Firmware, _ id: Int, base: Int, _ variant: ChecksumVariant
    ) -> CalibrationBlock {
        let range = base - variant.lead..<base + 0xC000
        let used = !firmware.isBlank(base..<base + 0xC000)
        func has(_ text: String) -> Bool { !firmware.positions(of: text, in: range).isEmpty }
        let gearbox: CalibrationBlock.Gearbox? = switch (has("EDC  SG"), has("EDC  AG")) {
        case (true, false): .manual
        case (false, true): .automatic
        default: nil
        }
        var number: Int?
        if firmware.word(base + 0x1000) != 0xC3C3 {
            let pointer = Int(firmware.word(base + 0x1002))
            if pointer < 0xBFFE { number = Int(firmware.word(base + pointer)) }
        }
        return .init(
            id: id, range: range, isUsed: used, gearbox: gearbox, number: number.flatMap { $0 < 100 ? $0 : nil })
    }

    /// Kinds that must appear once per block. Two candidates mean nobody knows which one works.
    private static let single: Set<MapKind> = [
        .driverWish, .torqueLimiter, .smokeLimiter, .fuelByAir, .fuelByPressure, .boostTarget, .boostLimit,
        .boostDuty, .durationSelector,
    ]

    private static func maps(
        _ firmware: Firmware, _ block: CalibrationBlock, _ reserved: [Range<Int>]
    ) -> [CalibrationMap] {
        let scanner = MapScanner(firmware: firmware, window: block.range, reserved: reserved)
        let tables = scanner.tables().map { table in
            let raw = stride(from: table.address, to: table.address + table.bytes, by: 2).map(firmware.signed)
            return (table: table, match: MapSignature.recognize(table, raw))
        }
        var totals: [MapKind: Int] = [:]
        for entry in tables { totals[entry.match.0, default: 0] += 1 }
        var ranks: [MapKind: Int] = [:]
        var maps = tables.map { table, match -> CalibrationMap in
            let (kind, found) = match
            let rank = ranks[kind, default: 0]
            ranks[kind] = rank + 1
            var confidence = found
            var doubt: String?
            if confidence == .doubtful { doubt = "Cette carte ressemble à « \(kind.title) », sans preuve suffisante." }
            let total = totals[kind, default: 0]
            if kind == .injectionDuration && total != 6 || kind == .injectionStart && total != 10 {
                confidence = .doubtful
                doubt = "Le fichier contient \(total) cartes de ce type au lieu de \(kind == .injectionDuration ? 6 : 10) : leur ordre n’est pas sûr."
            } else if single.contains(kind) && total > 1 {
                confidence = .doubtful
                doubt = "Plusieurs cartes ont cette forme : rien ne dit laquelle est utilisée."
            }
            // Recirculation and turbo duty share some identifiers. Only their first breakpoint tells them apart.
            if kind == .boostDuty, table.columns?.family != 0xEA {
                if totals[.recirculation, default: 0] == 0 {
                    confidence = .doubtful
                    doubt = "La carte de recyclage des gaz n’a pas été trouvée dans ce bloc, et elle ressemble à celle-ci. Rien ne prouve laquelle des deux tu vois."
                } else { confidence = min(confidence, .probable) }
            }
            let axes = kind.axes
            return CalibrationMap(
                key: .init(kind: kind, index: kind == .unknown ? table.address - block.range.lowerBound : rank),
                block: block.id, address: table.address, rows: table.rows.rescaled(axes.0),
                columns: table.columns?.rescaled(axes.1), confidence: confidence,
                temperature: kind == .injectionStart ? table.condition.map(MapScale.temperature.physical) : nil,
                doubt: doubt)
        }
        func word(_ kind: MapKind, _ address: Int?) {
            guard let address, !maps.contains(where: { $0.range.contains(address) }) else { return }
            maps.append(.init(
                key: .init(kind: kind, index: 0), block: block.id, address: address, rows: nil, columns: nil,
                confidence: .certain, temperature: nil, doubt: nil))
        }
        word(.boostCutoff, scanner.cutoff())
        word(.smokeSource, scanner.smokeSource())
        return maps.sorted { $0.address < $1.address }
    }

    public func maps(in block: Int) -> [CalibrationMap] { maps.filter { $0.block == block } }
    public func maps(_ kind: MapKind, in block: Int) -> [CalibrationMap] {
        maps.filter { $0.block == block && $0.kind == kind }
    }
    public func map(_ kind: MapKind, in block: Int, index: Int = 0) -> CalibrationMap? {
        maps.first { $0.block == block && $0.key == .init(kind: kind, index: index) }
    }
    /// The map holding this address.
    public func map(at address: Int) -> CalibrationMap? {
        var low = 0
        var high = maps.count
        while low < high {
            let middle = (low + high) / 2
            if maps[middle].range.upperBound <= address { low = middle + 1 } else { high = middle }
        }
        return low < maps.count && maps[low].range.contains(address) ? maps[low] : nil
    }
    /// The same map in the other blocks, compared with the values of a firmware.
    public func twins(of map: CalibrationMap, in current: Firmware? = nil) -> [MapTwin] {
        let firmware = current ?? firmware
        return maps.filter { $0.key == map.key && $0.block != map.block }.map { other in
            let relation: MapTwin.Relation =
                !other.sameAxes(as: map) ? .differentAxes
                : other.raw(in: firmware) == map.raw(in: firmware) ? .identical : .differentValues
            return MapTwin(map: other, relation: relation)
        }
    }
    /// Why this map cannot be edited, nil when it can.
    public func lock(of map: CalibrationMap) -> String? { restrictions.first ?? map.lock }

    /// Bytes outside every block and checksum: the program itself.
    var protected: [Range<Int>] {
        var ranges: [Range<Int>] = []
        var free = 0
        for block in blocks.map(\.range).sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if free < block.lowerBound { ranges.append(free..<block.lowerBound) }
            free = block.upperBound
        }
        ranges.append(free..<Firmware.size)
        return ranges
    }
}
