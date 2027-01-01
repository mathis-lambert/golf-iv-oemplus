import Foundation

/// Turns the words typed in a terminal into a call.
public enum Parser {
    public struct Call: Equatable, Sendable { public let command: String; public let values: [String: [String]] }

    /// The longest name wins: "report show" before "report".
    public static func command(_ words: [String]) -> (Command, rest: [String])? {
        for length in [2, 1] where words.count >= length {
            let name = words.prefix(length).joined(separator: " ")
            if let found = Command.all.first(where: { $0.name == name }) { return (found, Array(words.dropFirst(length))) }
        }
        return nil
    }

    /// `input` gives the text of the standard input, for `--json -`.
    public static func parse(_ words: [String], input: () -> String = { "" }) throws(Refusal) -> Call {
        guard let (command, rest) = command(words) else {
            let group = words.first.map { word in Command.all.filter { $0.name.hasPrefix(word) } } ?? []
            throw Refusal(.usage, words.isEmpty ? "Aucune commande." : "« \(words.prefix(2).joined(separator: " ")) » n’est pas une commande." + (group.isEmpty ? "" : " Proches : " + group.map(\.name).joined(separator: ", ") + "."), hint: "golfiv help")
        }
        var values = [String: [String]](), free = [String](), index = 0, closed = false
        while index < rest.count {
            let word = rest[index]
            index += 1
            if word == "--" , !closed { closed = true; continue }
            guard !closed, word.hasPrefix("--"), word.count > 2 else { free.append(word); continue }
            let parts = word.dropFirst(2).split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init), name = parts[0]
            if name == "json" {
                guard let text = parts.count > 1 ? parts[1] : index < rest.count ? rest[index] : nil else { throw Refusal(.usage, "« --json » attend un objet, ou - pour l’entrée standard.") }
                if parts.count == 1 { index += 1 }
                values.merge(try object(text == "-" ? input() : text)) { $1 }
                continue
            }
            guard let item = command.parameters.first(where: { $0.name == name }) else {
                throw Refusal(.usage, "« --\(name) » n’existe pas pour « \(command.name) ».", hint: command.usage)
            }
            if parts.count > 1 { values[name, default: []].append(parts[1]) }
            else if item.kind == .flag { values[name] = ["on"] }
            else if index < rest.count { values[name, default: []].append(rest[index]); index += 1 }
            else { throw Refusal(.usage, "« --\(name) » attend une valeur : \(item.kind.hint).", hint: command.usage) }
        }
        for item in command.positional where !free.isEmpty {
            if item.repeats { values[item.name] = free; free = [] } else { values[item.name] = [free.removeFirst()] }
        }
        guard free.isEmpty else { throw Refusal(.usage, "« \(free[0]) » est en trop. Mets un texte de plusieurs mots entre guillemets.", hint: command.usage) }
        _ = try Arguments(values, for: command)
        return Call(command: command.name, values: values)
    }

    private static func object(_ text: String) throws(Refusal) -> [String: [String]] {
        guard let object = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else { throw Refusal(.usage, "« --json » attend un objet JSON.") }
        var values = [String: [String]]()
        for (name, value) in object {
            func word(_ value: Any) throws(Refusal) -> String {
                switch value {
                case let text as String: return text
                case let number as NSNumber: return CFGetTypeID(number) == CFBooleanGetTypeID() ? number.boolValue ? "on" : "off" : number.stringValue
                case is NSNull: return ""
                default: throw Refusal(.usage, "« \(name) » attend une valeur simple.")
                }
            }
            if let list = value as? [Any] {
                var words = [String]()
                for item in list { words.append(try word(item)) }
                values[name] = words
            } else { values[name] = [try word(value)] }
        }
        return values
    }
}
