import Foundation

/// What the public manuals say of one family of control units: names, expected values, procedures.
public struct UnitLabels: Decodable, Identifiable, Sendable {
    public struct Field: Decodable, Sendable, Hashable {
        public let title: String
        public let unit: String?
        public let low, high: Double?
        /// Condition under which the expected values hold.
        public let when: String?
        /// Meaning of each flag, the rightmost being 0.
        public let bits: [String: String]?
        public let note: String?

        /// A value in volts is never judged against a range in degrees: the manual then describes another unit.
        public func speaks(_ other: String) -> Bool {
            func family(_ text: String) -> String {
                if text.hasPrefix("°C") { return "°C" }
                if text.hasPrefix("°") { return "°" }
                return text == "mg/cp" ? "mg/coup" : text
            }
            guard let unit, !unit.isEmpty, unit != "brut", !other.isEmpty else { return true }
            return family(unit) == family(other)
        }
        /// Nil when nothing is expected or when the control unit sent no number.
        public func fits(_ value: Double?) -> Bool? {
            guard let value, low != nil || high != nil else { return nil }
            return value >= (low ?? -.infinity) && value <= (high ?? .infinity)
        }
        public var range: String? {
            func text(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "fr_FR"))) }
            return switch (low, high) {
            case (let low?, let high?): low == high ? text(low) : text(low) + " à " + text(high)
            case (let low?, nil): "au moins " + text(low)
            case (nil, let high?): "au plus " + text(high)
            default: nil
            }
        }
    }
    public struct Group: Decodable, Sendable, Identifiable {
        public let number: Int
        public let title: String
        public let fields: [Field]
        public var id: Int { number }
    }
    public enum Risk: String, Decodable, Sendable { case low, medium, high }
    /// Procedure run by the control unit itself while the app keeps asking.
    public struct Setting: Decodable, Sendable, Identifiable {
        public let group: Int
        public let title: String
        public let purpose: String
        public let conditions: [String]
        public let steps: [String]
        public let success: String?
        public let risk: Risk
        public let login: Int?
        public var id: Int { group }
    }
    public struct Channel: Decodable, Sendable, Identifiable {
        public let number: Int
        public let title: String
        public let detail: String
        public let low, high: Int?
        public let unit: String?
        public let values: [String: String]?
        public let login: Int?
        public let risk: Risk
        public var id: Int { number }
    }
    public struct Output: Decodable, Sendable { public let code: Int; public let title: String }
    public struct Coding: Decodable, Sendable {
        public struct Option: Decodable, Sendable, Hashable { public let title: String; public let amount: Int }
        public let digits: String?
        public let options: [Option]?
    }
    public struct Login: Decodable, Sendable, Identifiable {
        public let code: Int
        public let purpose: String
        public var id: Int { code }
    }

    public static let all: [UnitLabels] = Reference.load("Labels")

    public let id: String
    private let module: String
    public let title: String
    public let engines, parts: [String]
    /// Read in a manual of this very family, or carried over from a close one.
    public let confirmed: Bool
    public let groups: [Group]
    public let settings: [Setting]
    public let channels: [Channel]
    public let outputs: [Output]
    public let coding: Coding?
    public let logins: [Login]

    private enum Key: String, CodingKey { case id, module, title, engines, parts, confidence, groups, settings, channels, outputs, coding, logins }
    public init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: Key.self)
        func list<T: Decodable>(_ key: Key) throws -> [T] { try box.decodeIfPresent([T].self, forKey: key) ?? [] }
        id = try box.decode(String.self, forKey: .id)
        module = try box.decode(String.self, forKey: .module)
        title = try box.decode(String.self, forKey: .title)
        engines = try list(.engines)
        parts = try list(.parts)
        confirmed = try box.decode(String.self, forKey: .confidence) == "confirmed"
        groups = try list(.groups)
        settings = try list(.settings)
        channels = try list(.channels)
        outputs = try list(.outputs)
        coding = try box.decodeIfPresent(Coding.self, forKey: .coding)
        logins = try list(.logins)
    }

    public func covers(_ module: Module) -> Bool { self.module == module.id }
    public func group(_ number: Int) -> Group? { groups.first { $0.number == number } }

    /// Families that may describe a control unit, the best guess first.
    public static func candidates(_ all: [UnitLabels], for module: Module, engine: String, identity: String) -> [UnitLabels] {
        let list = all.filter { $0.covers(module) }
        let plain = identity.uppercased().filter { !$0.isWhitespace }
        func score(_ item: UnitLabels) -> Int {
            (item.engines.contains(engine) ? 4 : 0) + (item.parts.contains { plain.contains($0.filter { !$0.isWhitespace }) } ? 2 : 0) + (item.confirmed ? 1 : 0)
        }
        // An engine is never given the values of another one.
        let ranked = list.map { ($0, score($0)) }.filter { module != .engine || $0.1 >= 2 }
        return ranked.enumerated().sorted { ($1.element.1, $0.offset) < ($0.element.1, $1.offset) }.map(\.element.0)
    }
    public static func outputs(_ all: [UnitLabels], for module: Module) -> [Int: String] {
        Dictionary(all.filter { $0.covers(module) }.flatMap(\.outputs).map { ($0.code, $0.title) }, uniquingKeysWith: { first, _ in first })
    }
}
