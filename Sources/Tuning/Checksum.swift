import Foundation

public enum ChecksumVariant: String, Codable, CaseIterable, Sendable {
    case rev1, rev2, y2002
    public var title: String {
        switch self {
        case .rev1: "V4.1, première disposition"
        case .rev2: "V4.1, seconde disposition"
        case .y2002: "Variante 2002"
        }
    }
    /// Addresses of the three calibration blocks.
    var bases: [Int] { self == .rev2 ? [0x58000, 0x64000, 0x70000] : [0x50000, 0x60000, 0x70000] }
    /// Bytes that belong to a block before its base.
    var lead: Int { self == .rev2 ? 0 : 0x4000 }
    var signature: Int { bases[0] + 8 }

    var regions: [Range<Int>] {
        let bounds: [Int]
        switch self {
        case .rev1:
            bounds = [0x10000, 0x14000, 0x4C000, 0x50000, 0x50B80, 0x5C000, 0x60000, 0x60B80, 0x6C000, 0x70000, 0x70B80, 0x7C000]
        case .rev2: bounds = [0x10000, 0x14000, 0x58000, 0x58B80, 0x64000, 0x70000, 0x70B80, 0x7C000]
        case .y2002:
            return [0x8000..<0x10000, 0x10000..<0x14000]
                + bases.flatMap { [$0 - 0x4000..<$0, $0..<$0 + 0xB80, $0 + 0xB80..<$0 + 0xC000] }
        }
        return zip(bounds, bounds.dropFirst()).map { $0..<$1 }
    }
}

public struct ChecksumRegion: Hashable, Sendable, Identifiable {
    public enum Status: String, Sendable {
        case correct, wrong, blank
        /// Holds data but its checksum was never filled in.
        case unsigned
        public var title: String {
            switch self {
            case .correct: "Juste"
            case .wrong: "Faux"
            case .blank: "Vide"
            case .unsigned: "Non renseigné"
            }
        }
    }
    public let range: Range<Int>
    public let status: Status
    public let stored: UInt32
    public let computed: UInt32
    public var id: Int { range.lowerBound }
    /// The four bytes holding the checksum.
    public var slot: Range<Int> { range.upperBound - 4..<range.upperBound }
}

/// Read-only verdict on the whole file.
public struct ChecksumReport: Hashable, Sendable {
    public struct Trial: Hashable, Sendable {
        public let variant: ChecksumVariant
        public let signed: Bool
        public let regions: [ChecksumRegion]
        /// Signature present and every region holding data is correct.
        public var passes: Bool {
            signed && regions.contains { $0.status == .correct }
                && regions.allSatisfy { $0.status == .correct || $0.status == .blank }
        }
    }
    public let trials: [Trial]
    public var passing: [Trial] { trials.filter(\.passes) }
    /// Set only when exactly one variant explains the whole file.
    public var variant: ChecksumVariant? { passing.count == 1 ? passing[0].variant : nil }
    /// The passing trial, or the nearest one, to show its regions.
    public var best: Trial {
        passing.first ?? trials.max { Self.score($0) < Self.score($1) }!
    }
    private static func score(_ trial: Trial) -> Double {
        let filled = trial.regions.filter { $0.status != .blank }
        return Double(filled.count { $0.status == .correct }) / Double(max(filled.count, 1)) + (trial.signed ? 1 : 0)
    }

    /// Why the checksums forbid editing, nil when they allow it.
    public var restriction: String? {
        switch passing.count {
        case 0:
            "Les sommes de contrôle ne sont pas toutes justes. Le fichier est abîmé, déjà retouché, ou d’une version inconnue."
        case 1 where variant == .y2002:
            "Ce fichier utilise la variante 2002. Son calcul est connu, mais n’a jamais été validé sur un vrai calculateur : l’atelier refuse de le modifier."
        case 1: nil
        default: "Plusieurs calculs de contrôle semblent convenir. Sans certitude sur le bon, l’atelier refuse de modifier le fichier."
        }
    }

    public init(_ firmware: Firmware) {
        trials = ChecksumVariant.allCases.map { variant in
            let seeds = variant == .y2002 ? Checksum.seeds2002(firmware) : nil
            return Trial(
                variant: variant, signed: firmware.text(at: variant.signature, count: 4) == "V4.1",
                regions: variant.regions.map { range in
                    let stored = firmware.long(range.upperBound - 4)
                    let computed = Checksum.value(firmware, range, variant, seeds)
                    let status: ChecksumRegion.Status =
                        firmware.isBlank(range) ? .blank
                        : stored == computed ? .correct
                        : stored == 0xC3C3C3C3 ? .unsigned : .wrong
                    return ChecksumRegion(range: range, status: status, stored: stored, computed: computed)
                })
        }
    }
}

/// Bosch V4.1 arithmetic: two 16-bit registers mixed with every word of a region.
enum Checksum {
    struct State: Equatable { var a, b: UInt16 }
    static let common = State(a: 0x8631, b: 0xEFCD)

    static func rotateLeft(_ value: UInt16, _ count: UInt16) -> UInt16 {
        let count = count & 15
        return count == 0 ? value : value << count | value >> (16 - count)
    }

    /// The range length must be a multiple of four.
    static func mix(_ firmware: Firmware, _ range: Range<Int>, _ seed: State) -> State {
        firmware.bytes.withUnsafeBufferPointer { bytes in
            func word(_ address: Int) -> UInt16 { UInt16(bytes[address]) | UInt16(bytes[address + 1]) << 8 }
            var a = seed.a
            var b = seed.b
            var position = range.lowerBound
            while position < range.upperBound {
                a ^= word(position)
                let turn = b & 15
                a = rotateLeft(a, turn)
                b = b &- word(position + 2) &- (turn == 0 ? 0 : a & 1)
                b ^= a
                position += 4
                guard position < range.upperBound else { break }
                a = a &- word(position) &+ 0xDAAC
                b ^= word(position + 2)
                b = rotateLeft(b, 16 - (a & 15))
                position += 4
            }
            return State(a: a, b: b)
        }
    }

    static func finish(_ state: State, _ key: State) -> UInt32 {
        UInt32(state.b ^ rotateLeft(key.b, key.a)) << 16 | UInt32(state.a &- key.a &+ 0xDAAC)
    }

    struct Seeds2002 { let code, boot: State }
    static func seeds2002(_ firmware: Firmware) -> Seeds2002 {
        let code = mix(firmware, 0x14000..<0x4C000, common)
        var boot = mix(firmware, 0..<0x8000, State(a: 0, b: 0))
        boot.a = (boot.a &- 0x79CF) ^ 0xD565
        boot.b = boot.b &- 0x1033 &+ 0x308A
        return .init(code: code, boot: boot)
    }

    static func value(
        _ firmware: Firmware, _ range: Range<Int>, _ variant: ChecksumVariant, _ seeds: Seeds2002? = nil
    ) -> UInt32 {
        let content = range.lowerBound..<range.upperBound - 4
        let zero = State(a: 0, b: 0)
        guard variant == .y2002 else {
            return finish(mix(firmware, content, range.lowerBound == 0x10000 ? zero : common), common)
        }
        let seeds = seeds ?? seeds2002(firmware)
        switch range.lowerBound {
        case 0x8000: return finish(mix(firmware, content, seeds.boot), State(a: 0x4531, b: 0x3550))
        case 0x10000: return finish(mix(firmware, content, zero), common)
        default: return finish(mix(firmware, content, seeds.code), seeds.code)
        }
    }

    /// Rewrites the checksum of the regions that hold a changed byte, nothing else.
    static func repair(_ firmware: inout Firmware, changed: [Range<Int>], variant: ChecksumVariant) -> [Range<Int>] {
        let touched = variant.regions.filter { region in changed.contains { $0.overlaps(region) } }
        for region in touched {
            firmware.write(long: value(firmware, region, variant), at: region.upperBound - 4)
        }
        return touched
    }
}
