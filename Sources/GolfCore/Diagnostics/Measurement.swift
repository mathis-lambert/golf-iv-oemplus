import Foundation

/// One field of a measuring block. Three bytes, a type and two operands.
public struct Measurement: Equatable, Sendable {
    public let text: String
    public let unit: String
    /// Nil for flags and text.
    public let number: Double?

    public init(_ kind: UInt8, _ first: UInt8, _ second: UInt8) {
        let a = Double(first)
        let b = Double(second)
        let word = a * 256 + b
        func value(_ number: Double, _ unit: String, _ places: Int) -> (Double?, String, String) {
            (number, unit, number.formatted(.number.precision(.fractionLength(places)).locale(Self.french)))
        }
        let result: (Double?, String, String)
        switch kind {
        case 1: result = value(0.2 * a * b, "tr/min", 0)
        case 2: result = value(0.002 * a * b, "%", 1)
        case 3: result = value(0.002 * a * b, "°", 1)
        case 4: result = value(0.01 * a * abs(b - 127), b > 127 ? "° après PMH" : "° avant PMH", 1)
        case 5: result = value(0.1 * a * (b - 100), "°C", 1)
        case 6, 21: result = value(0.001 * a * b, "V", 2)
        case 7: result = value(0.01 * a * b, "km/h", 0)
        case 8: result = value(0.1 * a * b, "", 1)
        case 9: result = value(0.02 * a * (b - 127), "°", 1)
        case 10: result = (nil, "", second == 0 ? "Froid" : "Chaud")
        case 11: result = value(0.0001 * a * (b - 128) + 1, "", 3)
        case 12: result = value(0.001 * a * b, "Ω", 2)
        case 13: result = value(0.001 * a * (b - 127), "mm", 2)
        case 14: result = value(0.005 * a * b, "bar", 2)
        case 15: result = value(0.01 * a * b, "ms", 2)
        case 16: result = (nil, "", Self.bits(first) + " " + Self.bits(second))
        case 17: result = (nil, "", Self.ascii(first, second))
        case 18: result = value(0.04 * a * b, "mbar", 0)
        case 19: result = value(0.01 * a * b, "l", 1)
        case 20: result = value(a * (b - 128) / 128, "%", 1)
        case 22: result = value(0.001 * a * b, "ms", 2)
        case 23: result = value(a * b / 256, "%", 1)
        case 24: result = value(0.001 * a * b, "A", 2)
        case 25: result = value(1.421 * b + a / 182, "g/s", 1)
        case 26: result = value(b - a, "°C", 0)
        case 27: result = value(0.01 * a * abs(b - 128), b < 128 ? "° après PMH" : "° avant PMH", 1)
        case 28: result = value(b - a, "", 0)
        case 31: result = value(a * b / 2560, "", 2)
        case 33: result = value(first == 0 ? 100 * b : 100 * b / a, "%", 0)
        case 34: result = value(0.01 * a * (b - 128), "° vil.", 1)
        case 35: result = value(0.01 * a * b, "l/h", 1)
        case 36: result = value(2560 * a + 10 * b, "km", 0)
        case 37: result = (nil, "", Self.ascii(first, second))
        case 39: result = value(a * b / 256, "mg/cp", 1)
        case 41: result = value(b + 255 * a, "Ah", 0)
        case 43: result = value(0.1 * b + 25.5 * a, "V", 1)
        case 44: result = (nil, "", String(format: "%02d:%02d", first, second))
        case 47: result = value(a * (b - 128), "ms", 0)
        case 48: result = value(b + 255 * a, "", 0)
        case 49: result = value(0.04 * a * b, "mg/cp", 0)
        case 50: result = value((b - 128) / (first == 0 ? 0.01 : 0.01 * a), "mbar", 0)
        case 51: result = value(a * (b - 128) / 255, "mg/cp", 2)
        case 52: result = value(0.02 * a * b - a, "Nm", 0)
        case 53: result = value(1.4222 * (b - 128) + 0.006 * a, "g/s", 1)
        case 54: result = value(word, "", 0)
        case 55: result = value(a * b / 200, "s", 1)
        case 60: result = value(0.01 * word, "s", 2)
        case 62: result = value(0.256 * a * b, "S", 0)
        case 64: result = value(a + b, "Ω", 0)
        case 66: result = value(a * b / 511.12, "V", 1)
        default: result = (nil, "", String(format: "%02X %02X %02X", kind, first, second))
        }
        (number, unit, text) = result
    }

    /// Group 000: the control unit sends a number without saying what it is.
    init(raw byte: UInt8) {
        text = "\(byte)"
        unit = ""
        number = Double(byte)
    }
    init(text: String, unit: String, number: Double?) {
        self.text = text
        self.unit = unit
        self.number = number
    }

    /// Fixed part of a field, for the control units that send formulas once and values afterwards.
    struct Cell: Equatable, Sendable {
        let kind, factor: UInt8
        let table: [UInt8]

        static func decode(_ bytes: [UInt8]) throws -> [Cell] {
            var cells = [Cell](), rest = bytes[...]
            while !rest.isEmpty {
                guard rest.count >= 3, let kind = rest.popFirst(), let factor = rest.popFirst(), let count = rest.popFirst(), rest.count >= Int(count) else { throw LinkError.malformed }
                cells.append(Cell(kind: kind, factor: factor, table: Array(rest.prefix(Int(count)))))
                rest = rest.dropFirst(Int(count))
            }
            guard !cells.isEmpty else { throw LinkError.malformed }
            return cells
        }

        func value(_ byte: UInt8) -> Measurement {
            if table.isEmpty { return Measurement(kind, factor, byte) }
            if kind == 0x8D {
                let words = table.split(separator: 3, omittingEmptySubsequences: false)
                let word = Int(byte) < words.count ? String(decoding: words[Int(byte)].map { (32...126).contains($0) ? $0 : 32 }, as: UTF8.self) : "\(byte)"
                return Measurement(text: word.trimmingCharacters(in: .whitespaces), unit: "", number: nil)
            }
            guard table.count == 17, [0x8B, 0x8C, 0x93].contains(kind) else { return Measurement(text: String(format: "%02X", byte), unit: "", number: nil) }
            let step = Int(byte / 16)
            let low = Double(table[step]), high = Double(table[step + 1])
            let read = low + (high - low) * Double(byte % 16) / 16
            let number = kind == 0x8B ? read * Double(factor) : read - Double(factor)
            return Measurement(text: number.formatted(.number.precision(.fractionLength(0)).locale(french)), unit: kind == 0x8B ? "tr/min" : kind == 0x8C ? "°C" : "°", number: number)
        }
    }

    public static func decode(_ bytes: [UInt8]) throws -> [Measurement] {
        guard !bytes.isEmpty, bytes.count.isMultiple(of: 3) else { throw LinkError.malformed }
        return stride(from: 0, to: bytes.count, by: 3).map { Measurement(bytes[$0], bytes[$0 + 1], bytes[$0 + 2]) }
    }

    private static let french = Locale(identifier: "fr_FR")
    private static func bits(_ byte: UInt8) -> String {
        let text = String(byte, radix: 2)
        return String(repeating: "0", count: 8 - text.count) + text
    }
    private static func ascii(_ bytes: UInt8...) -> String {
        String(decoding: bytes.map { (32...126).contains($0) ? $0 : 32 }, as: UTF8.self)
            .trimmingCharacters(in: .whitespaces)
    }
}
