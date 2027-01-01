import Foundation

/// A table found by its shape alone, before anyone says what it is.
struct RawTable: Hashable, Sendable {
    let rows: MapAxis
    let columns: MapAxis?
    let address: Int
    /// Rank and size of the run of tables sharing these axes.
    var rank = 0
    var run = 1
    var condition: Int16?
    /// False when several readings of the layout remain possible.
    var proven = true

    var bytes: Int { rows.count * (columns?.count ?? 1) * 2 }
    var strict: Bool { [rows, columns].compactMap { $0 }.allSatisfy { MapScanner.isStrict($0.raw) } }
}

/// Finds axes and tables inside one calibration block.
struct MapScanner {
    let firmware: Firmware
    let window: Range<Int>
    /// Checksum locations, never part of a map.
    let reserved: [Range<Int>]

    private static let families: Set<UInt8> = [
        0xC0, 0xC1, 0xC2, 0xC4, 0xC5, 0xDA, 0xDB, 0xDD, 0xDE, 0xE0, 0xE4, 0xE5, 0xE8, 0xE9, 0xEA, 0xEB, 0xEC, 0xF9, 0xFE,
    ]
    private static let largest = 800

    static func isStrict(_ raw: [Int16]) -> Bool {
        let pairs = zip(raw, raw.dropFirst())
        return pairs.allSatisfy { $0 < $1 } || pairs.allSatisfy { $0 > $1 }
    }

    func axis(at address: Int) -> MapAxis? {
        guard address >= window.lowerBound, address + 8 <= window.upperBound else { return nil }
        let identifier = firmware.word(address)
        let family = UInt8(identifier >> 8)
        guard Self.families.contains(family) else { return nil }
        let count = Int(firmware.word(address + 2))
        guard count >= 2, count <= (family >= 0xE0 && family < 0xF0 ? 32 : 31), address + 4 + 2 * count <= window.upperBound
        else { return nil }
        let raw = (0..<count).map { firmware.signed(address + 4 + 2 * $0) }
        let pairs = zip(raw, raw.dropFirst())
        guard raw.first != raw.last, pairs.allSatisfy({ $0 <= $1 }) || pairs.allSatisfy({ $0 >= $1 }) else { return nil }
        return MapAxis(address: address, identifier: identifier, raw: raw, scale: .raw)
    }

    private func fits(_ range: Range<Int>) -> Bool {
        range.lowerBound >= window.lowerBound && range.upperBound <= window.upperBound
            && !reserved.contains { $0.overlaps(range) }
    }

    /// Two-axis tables first, then curves in the remaining gaps.
    func tables() -> [RawTable] {
        var found: [RawTable] = []
        var gaps: [Range<Int>] = []
        var free = window.lowerBound
        var position = window.lowerBound
        while position + 8 < window.upperBound {
            if let (tables, end) = surfaces(at: position) {
                found += tables
                if free < position { gaps.append(free..<position) }
                position = end
                free = end
            } else {
                position += 2
            }
        }
        if free < window.upperBound { gaps.append(free..<window.upperBound) }
        for gap in gaps {
            var position = gap.lowerBound
            while position + 8 < gap.upperBound {
                if let axis = axis(at: position), axis.end + 2 * axis.count <= gap.upperBound,
                    fits(position..<axis.end + 2 * axis.count)
                {
                    found.append(RawTable(rows: axis, columns: nil, address: axis.end))
                    position = axis.end + 2 * axis.count
                } else {
                    position += 2
                }
            }
        }
        return found.sorted { $0.address < $1.address }
    }

    private func surfaces(at start: Int) -> (tables: [RawTable], end: Int)? {
        guard let rows = axis(at: start), let columns = axis(at: rows.end) else { return nil }
        let size = rows.count * columns.count * 2
        guard size < Self.largest else { return nil }
        func run(from base: Int, _ count: Int, _ selector: MapAxis?, proven: Bool = true) -> [RawTable] {
            (0..<count).map {
                RawTable(
                    rows: rows, columns: columns, address: base + $0 * size, rank: $0, run: count,
                    condition: selector?.raw[$0], proven: proven)
            }
        }
        // Tables first, their selector right behind: the selector proves the count.
        for count in 2...10 {
            let behind = columns.end + count * size
            guard fits(start..<behind) else { break }
            if let selector = selector(at: behind), selector.count == count {
                let end = behind + 4 + 4 * count
                guard fits(start..<end) else { continue }
                return (run(from: columns.end, count, selector), end)
            }
        }
        // Selector first: two published readings of its length, keep the one the next bytes confirm.
        if let selector = selector(at: columns.end) {
            let count = selector.count
            let bases = Set([4 + 4 * count, max(16, 4 + 2 * count)]).map { columns.end + $0 }.sorted()
            let confirmed = bases.filter { base in
                let end = base + count * size
                return fits(start..<end) && isBoundary(end) && firmware.word(end - 2) != 0xC3C3
            }
            let base = confirmed.first ?? bases[0]
            let end = base + count * size
            guard fits(start..<end) else { return nil }
            return (run(from: base, count, selector, proven: confirmed.count == 1), end)
        }
        let end = columns.end + size
        guard fits(start..<end) else { return nil }
        // A third axis without an index is a layout nobody documented.
        return ([RawTable(rows: rows, columns: columns, address: columns.end, proven: axis(at: columns.end) == nil)], end)
    }

    /// An axis followed by ascending map numbers in the high bytes.
    private func selector(at address: Int) -> MapAxis? {
        guard let axis = axis(at: address), axis.count <= 10, axis.end + 2 * axis.count <= window.upperBound,
            Self.isStrict(axis.raw)
        else { return nil }
        let indexes = (0..<axis.count).map { firmware.word(axis.end + 2 * $0) }
        let valid = indexes.allSatisfy { ($0 & 0xFF == 0 || $0 & 0xFF == 0x40) && $0 >> 8 <= 9 }
        return valid && zip(indexes, indexes.dropFirst()).allSatisfy { $0 <= $1 } && indexes.last != indexes.first ? axis : nil
    }

    private func isBoundary(_ address: Int) -> Bool {
        address + 2 >= window.upperBound || firmware.word(address) == 0xC3C3 || axis(at: address) != nil
    }

    /// Cutoff pressure, found by the code sequence around it.
    func cutoff() -> Int? {
        let first = firmware.positions(
            of: [0xD2, 0x00, 0xFC, 0x03, 0, 0, 0, 0, 0x04, 0x00, nil, nil, nil, 0xC3, 0, 0], in: window).map { $0 + 16 }
        let second = firmware.positions(of: [0xDF, 0x7A, 0x28, 0, 0, 0, 0, 0, 0xDF, 0x7A], in: window).map { $0 - 2 }
        let found = Set((first.isEmpty ? second : first).map { address in
            address + 2 <= window.upperBound && address >= window.lowerBound && firmware.word(address) == 0xC300
                ? address - 2 : address
        }).filter { fits($0..<$0 + 2) && (1_501..<3_200).contains(Int(firmware.word($0))) }
        return found.count == 1 ? found.first : nil
    }

    /// Word choosing the smoke limiter input: 0 for air mass, 0x101 for pressure.
    func smokeSource() -> Int? {
        let found = firmware.positions(of: [0x41, 0x02, nil, nil, 0x00, 0x01, 0x01, 0x00], in: window).map { $0 + 2 }
            .filter { fits($0..<$0 + 2) && [0, 0x101].contains(firmware.word($0)) }
        return found.count == 1 ? found[0] : nil
    }
}
