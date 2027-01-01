import Foundation

/// JSON whose fields keep their order, so that an answer reads from the most useful to the least.
public enum JSON: Sendable, Equatable, ExpressibleByStringLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    case null, bool(Bool), number(Decimal), string(String), array([JSON]), object([Field])
    public struct Field: Sendable, Equatable { public let name: String; public let value: JSON }

    public init(stringLiteral value: String) { self = .string(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(integerLiteral value: Int) { self = .number(Decimal(value)) }
    public init(arrayLiteral elements: JSON...) { self = .array(elements) }
    /// Absent values leave no field behind.
    public init(dictionaryLiteral elements: (String, JSON)...) { self = .object(elements.filter { $0.1 != .null }.map { Field(name: $0.0, value: $0.1) }) }

    public static func text(_ value: String?) -> JSON { value.map { $0.isEmpty ? .null : .string($0) } ?? .null }
    public static func whole(_ value: Int?) -> JSON { value.map { .number(Decimal($0)) } ?? .null }
    public static func money(_ value: Decimal?) -> JSON { value.map(JSON.number) ?? .null }
    /// Three decimals are more than any sensor of the car gives.
    public static func measure(_ value: Double?) -> JSON {
        guard let value, value.isFinite else { return .null }
        return .number(Decimal(string: String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), value)) ?? 0)
    }
    /// Nothing at all when the list is empty.
    public static func some(_ list: [JSON]) -> JSON { list.isEmpty ? .null : .array(list) }

    /// Fields of one, then fields of the other.
    public static func + (left: JSON, right: JSON) -> JSON {
        guard case .object(let head) = left, case .object(let tail) = right else { return left }
        return .object(head + tail)
    }
    public subscript(name: String) -> JSON? { if case .object(let fields) = self { fields.first { $0.name == name }?.value } else { nil } }

    public func written(pretty: Bool = false) -> String {
        var out = ""
        write(into: &out, pretty: pretty, depth: 0)
        return out
    }
    private func write(into out: inout String, pretty: Bool, depth: Int) {
        func line(_ depth: Int) { if pretty { out += "\n" + String(repeating: "  ", count: depth) } }
        switch self {
        case .null: out += "null"
        case .bool(let value): out += value ? "true" : "false"
        case .number(let value): out += "\(value)"
        case .string(let value): Self.quote(value, into: &out)
        case .array(let list):
            out += "["
            for (index, item) in list.enumerated() { if index > 0 { out += "," }; line(depth + 1); item.write(into: &out, pretty: pretty, depth: depth + 1) }
            if !list.isEmpty { line(depth) }
            out += "]"
        case .object(let fields):
            out += "{"
            for (index, field) in fields.enumerated() {
                if index > 0 { out += "," }
                line(depth + 1)
                Self.quote(field.name, into: &out)
                out += pretty ? ": " : ":"
                field.value.write(into: &out, pretty: pretty, depth: depth + 1)
            }
            if !fields.isEmpty { line(depth) }
            out += "}"
        }
    }
    private static func quote(_ text: String, into out: inout String) {
        out += "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case _ where scalar.value < 0x20: out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        out += "\""
    }

    /// Spreads a compact text over lines, fields in the order they came.
    public static func reindent(_ text: String) -> String {
        var out = "", depth = 0, quoted = false, escaped = false, before: Character = " "
        func line() { out += "\n" + String(repeating: "  ", count: depth) }
        for letter in text {
            if quoted {
                out.append(letter)
                if escaped { escaped = false } else if letter == "\\" { escaped = true } else if letter == "\"" { quoted = false }
            } else {
                switch letter {
                case "{", "[": if before == "{" || before == "[" { line() }; out.append(letter); depth += 1
                case "}", "]": depth -= 1; if before != "{", before != "[" { line() }; out.append(letter)
                case ",": out.append(letter); line()
                case ":": out += ": "
                default:
                    if before == "{" || before == "[" { line() }
                    out.append(letter)
                    quoted = letter == "\""
                }
            }
            before = letter
        }
        return out
    }
}
