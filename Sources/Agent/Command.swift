import Foundation

/// One thing the app can do for an agent. The help, the checks and the documentation all come from here.
public struct Command: Sendable, Identifiable {
    public enum Effect: String, Sendable, CaseIterable {
        case read, view, record, listen, act
        public var meaning: String {
            switch self {
            case .read: "Lit ce que l’app sait déjà."
            case .view: "Change ce qui est à l’écran."
            case .record: "Écrit dans les données de l’app."
            case .listen: "Interroge la voiture sans rien y changer."
            case .act: "Agit sur la voiture. Le propriétaire doit accepter dans l’app."
            }
        }
    }
    public let name: String
    public let summary: String
    public let effect: Effect
    public let parameters: [Parameter]
    public let example: String
    public var id: String { name }
    public init(_ name: String, _ effect: Effect, _ summary: String, _ parameters: [Parameter] = [], example: String = "") {
        self.name = name
        self.effect = effect
        self.summary = summary
        self.parameters = parameters
        self.example = "golfiv " + name + (example.isEmpty ? "" : " " + example)
    }
    public var positional: [Parameter] { parameters.filter(\.positional) }

    public var usage: String {
        (["golfiv", name] + parameters.map { item in
            let word = item.positional ? "<\(item.name)>" : item.kind == .flag ? "--\(item.name)" : "--\(item.name) \(item.kind.hint)"
            let whole = item.repeats ? word + "…" : word
            return item.required ? whole : "[\(whole)]"
        }).joined(separator: " ")
    }
    public var described: JSON {
        ["command": .string(name), "summary": .string(summary), "effect": .string(effect.rawValue), "usage": .string(usage),
         "parameters": .some(parameters.map { ["name": .string($0.name), "type": .string($0.kind.hint), "required": $0.required ? true : .null, "positional": $0.positional ? true : .null, "repeats": $0.repeats ? true : .null, "summary": .string($0.summary)] }),
         "example": .string(example)]
    }
}

public struct Parameter: Sendable {
    public enum Kind: Sendable, Equatable {
        case text, whole, money, day, toggle, flag, choice([String])
        public var hint: String {
            switch self {
            case .text: "texte"
            case .whole: "entier"
            case .money: "12.50"
            case .day: "AAAA-MM-JJ"
            case .toggle: "on|off"
            case .flag: "drapeau"
            case .choice(let list): list.joined(separator: "|")
            }
        }
    }
    public let name: String
    public let kind: Kind
    public let summary: String
    public var required = false
    public var positional = false
    public var repeats = false

    /// An option, by its name.
    public static func option(_ name: String, _ kind: Kind, _ summary: String, required: Bool = false, repeats: Bool = false) -> Parameter {
        Parameter(name: name, kind: kind, summary: summary, required: required, repeats: repeats)
    }
    /// A word given at its place.
    public static func word(_ name: String, _ kind: Kind = .text, _ summary: String, required: Bool = true, repeats: Bool = false) -> Parameter {
        Parameter(name: name, kind: kind, summary: summary, required: required, positional: true, repeats: repeats)
    }
}

/// What went wrong, and what to do next.
public struct Refusal: Error, Sendable, Equatable {
    public enum Kind: String, Sendable, CaseIterable {
        case failed, usage, unreachable, missing, refused, busy, car
        /// Exit code of the command.
        public var exit: Int32 { Int32(Self.allCases.firstIndex(of: self)!) + 1 }
        public var meaning: String {
            switch self {
            case .failed: "L’app n’a pas pu le faire."
            case .usage: "La commande est mal écrite."
            case .unreachable: "L’app ne répond pas."
            case .missing: "Rien ne porte cet identifiant ou ce nom."
            case .refused: "Le propriétaire a refusé, n’a pas répondu, ou n’autorise pas les agents."
            case .busy: "L’app est occupée. Réessaie plus tard."
            case .car: "La voiture ou le connecteur ne répond pas."
            }
        }
    }
    public let kind: Kind
    public let message: String
    public let hint: String?
    public init(_ kind: Kind, _ message: String, hint: String? = nil) {
        self.kind = kind
        self.message = message
        self.hint = hint
    }
    public var json: JSON { ["error": ["code": .string(kind.rawValue), "message": .string(message), "hint": .text(hint)]] }
}

/// Values of one call, checked against its command.
public struct Arguments: Sendable, Equatable {
    public let values: [String: [String]]

    public init(_ raw: [String: [String]], for command: Command) throws(Refusal) {
        let help = "golfiv help " + command.name
        for (name, list) in raw {
            guard let item = command.parameters.first(where: { $0.name == name }) else {
                throw Refusal(.usage, "« \(name) » n’existe pas pour « \(command.name) ». Connus : " + (command.parameters.map(\.name).joined(separator: ", ")) + ".", hint: help)
            }
            guard list.count == 1 || item.repeats && !list.isEmpty else { throw Refusal(.usage, "« \(name) » attend une seule valeur.", hint: help) }
            for text in list { try Self.check(text, item, help) }
        }
        if let absent = command.parameters.first(where: { $0.required && raw[$0.name]?.contains { !$0.isEmpty } != true }) {
            throw Refusal(.usage, "« \(absent.name) » est nécessaire : \(absent.summary)", hint: command.usage)
        }
        values = raw
    }
    private static func check(_ text: String, _ item: Parameter, _ help: String) throws(Refusal) {
        // An empty value erases an optional field.
        if text.isEmpty, !item.required { return }
        let good = switch item.kind {
        case .text: text.count <= 20_000
        case .whole: Int(text) != nil
        case .money: money(text) != nil
        case .day: day(text) != nil
        case .toggle, .flag: ["on", "off", "true", "false"].contains(text)
        case .choice(let list): list.contains(text)
        }
        guard good else { throw Refusal(.usage, "« \(text.prefix(60)) » ne convient pas à « \(item.name) ». Attendu : \(item.kind.hint).", hint: help) }
    }
    private static func money(_ text: String) -> Decimal? {
        text.replacingOccurrences(of: ",", with: ".").wholeMatch(of: /[0-9]{1,9}(\.[0-9]{1,2})?/).flatMap { Decimal(string: String($0.0), locale: Locale(identifier: "en_US_POSIX")) }
    }
    /// Noon, so that a change of time zone never moves the day.
    private static func day(_ text: String) -> Date? {
        guard let match = text.wholeMatch(of: /(\d{4})-(\d{2})-(\d{2})/), let year = Int(match.1), let month = Int(match.2), let day = Int(match.3) else { return nil }
        let parts = DateComponents(year: year, month: month, day: day, hour: 12)
        guard let date = Calendar(identifier: .gregorian).date(from: parts), Calendar(identifier: .gregorian).component(.day, from: date) == day, (1950...2150).contains(year) else { return nil }
        return date
    }
    public static func day(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    /// Given, even to erase.
    public func has(_ name: String) -> Bool { values[name] != nil }
    public func text(_ name: String) -> String? { values[name]?.first.flatMap { $0.isEmpty ? nil : $0 } }
    public func list(_ name: String) -> [String] { (values[name] ?? []).filter { !$0.isEmpty } }
    public func whole(_ name: String) -> Int? { text(name).flatMap { Int($0) } }
    public func money(_ name: String) -> Decimal? { text(name).flatMap(Self.money) }
    public func day(_ name: String) -> Date? { text(name).flatMap(Self.day) }
    public func on(_ name: String) -> Bool? { text(name).map { $0 == "on" || $0 == "true" } }
}
