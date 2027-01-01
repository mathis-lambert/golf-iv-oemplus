import Foundation

public enum ControllerFamily: String, Codable, Sendable {
    /// Unit injectors, the only family opened for editing.
    case edc15p
    /// Early unit injector programs, whose tables were not studied.
    case edc15p6
    case edc15v, me7, unknown

    public var title: String {
        switch self {
        case .edc15p: "Bosch EDC15P"
        case .edc15p6: "Bosch EDC15P, première génération"
        case .edc15v: "Bosch EDC15V ou VM+"
        case .me7: "Bosch ME7"
        case .unknown: "Calculateur non reconnu"
        }
    }
    /// Why the file opens for information only.
    public var restriction: String? {
        switch self {
        case .edc15p: nil
        case .edc15p6: "Ce programme range ses cartes autrement et cette variante n’a pas été étudiée. Consultation seulement."
        case .edc15v: "Ce calculateur de TDI à pompe utilise d’autres cartes et d’autres unités. Consultation seulement."
        case .me7: "Ce calculateur essence a ses propres sommes de contrôle et ses propres cartes. Consultation seulement."
        case .unknown: "Rien ne prouve que ce fichier vienne d’un calculateur pris en charge. Consultation seulement."
        }
    }
}

/// Markings printed inside the file.
public struct FirmwareIdentity: Hashable, Sendable {
    public struct Mark: Hashable, Sendable {
        public let text: String
        public let address: Int
    }

    public let family: ControllerFamily
    /// Volkswagen part numbers.
    public let references: [Mark]
    public let engines: [Mark]
    public let versions: [Mark]
    /// Bosch hardware numbers, 0281… for diesel, 0261… for petrol.
    public let hardware: [Mark]
    /// Bosch software numbers, 1037…
    public let software: [Mark]
    /// Contradictions that forbid editing.
    public let conflicts: [String]
    /// Differences worth showing, often normal between gearboxes.
    public let notes: [String]

    public var reference: String? { references.first?.text }
    public var engine: String? { engines.first?.text }
    public var version: String? { versions.first?.text }
    public var hardwareNumber: String? { hardware.first?.text }
    public var softwareNumber: String? { software.first?.text }
    /// Sample file made by the app.
    public var isDemo: Bool { reference?.hasPrefix("DEMO") == true }

    public init(_ firmware: Firmware) {
        var references: [Mark] = []
        var engines: [Mark] = []
        var versions: [Mark] = []
        var hardware: [Mark] = []
        func add(_ text: String?, _ address: Int, to list: inout [Mark]) {
            if let text, !text.isEmpty { list.append(.init(text: text, address: address)) }
        }
        for anchor in firmware.positions(of: "EDC  ") where anchor >= 20 {
            add(firmware.text(at: anchor - 20, count: 12), anchor - 20, to: &references)
            add(firmware.text(at: anchor - 8, count: 8), anchor - 8, to: &engines)
            add(firmware.text(at: anchor + 5, count: 8)?.replacingOccurrences(of: " ", with: ""), anchor + 5, to: &versions)
        }
        references.removeAll { !Self.isReference($0.text) }
        for position in firmware.positions(of: "906") where position >= 3 {
            guard !references.contains(where: { ($0.address..<$0.address + 12).contains(position) }),
                let text = Self.looseReference(firmware, at: position - 3)
            else { continue }
            references.append(.init(text: text, address: position - 3))
        }
        for prefix in ["0281", "0261"] {
            for position in firmware.positions(of: prefix) {
                add(Self.number(firmware, at: position), position, to: &hardware)
            }
        }
        let software = firmware.positions(of: "1037").compactMap { position in
            Self.number(firmware, at: position).map { Mark(text: $0, address: position) }
        }

        self.references = references.sorted { $0.address < $1.address }
        self.engines = engines
        self.versions = versions
        self.hardware = hardware.sorted { $0.address < $1.address }
        self.software = software

        func distinct(_ marks: [Mark]) -> [String] { Array(Set(marks.map(\.text))).sorted() }
        var conflicts: [String] = []
        for (title, marks) in [("références", references), ("numéros Bosch", hardware), ("numéros de logiciel", software)] {
            let texts = distinct(marks)
            if texts.count > 1 {
                conflicts.append("Le fichier contient plusieurs \(title) : \(texts.joined(separator: ", ")). Il a pu être assemblé à partir de deux voitures.")
            }
        }
        self.conflicts = conflicts
        var notes: [String] = []
        for (title, marks) in [("textes moteur", engines), ("versions", versions)] where distinct(marks).count > 1 {
            notes.append("Plusieurs \(title) : \(distinct(marks).joined(separator: ", ")). C’est courant quand un fichier sert à plusieurs boîtes de vitesses.")
        }
        self.notes = notes
        family = Self.family(
            references: distinct(references), petrol: hardware.contains { $0.text.hasPrefix("0261") }, firmware)
    }

    /// Three characters, 906 or DEMO’s own form, three digits, up to two letters.
    private static func isReference(_ text: String) -> Bool {
        let text = text.replacingOccurrences(of: " ", with: "")
        guard (9...12).contains(text.count) else { return false }
        if text.hasPrefix("DEMO") { return true }
        return text.first == "0" && text.dropFirst(3).hasPrefix("906") && text.dropFirst(6).prefix(3).allSatisfy(\.isNumber)
            && text.dropFirst(9).allSatisfy { $0.isLetter && $0.isUppercase } && text.count <= 11
    }
    private static func looseReference(_ firmware: Firmware, at start: Int) -> String? {
        for count in [11, 10, 9] {
            if let text = firmware.text(at: start, count: count), text.count == count, isReference(text) { return text }
        }
        return nil
    }
    /// Ten characters, all digits except in the sample file.
    private static func number(_ firmware: Firmware, at position: Int) -> String? {
        func digit(_ address: Int) -> Bool {
            firmware.bytes.indices.contains(address) && (0x30...0x39).contains(firmware.bytes[address])
        }
        guard !digit(position - 1), !digit(position + 10), let text = firmware.text(at: position, count: 10), text.count == 10
        else { return nil }
        let tail = text.dropFirst(4)
        return tail.allSatisfy(\.isNumber) || tail.hasPrefix("DEMO") ? text : nil
    }

    private static func family(references: [String], petrol: Bool, _ firmware: Firmware) -> ControllerFamily {
        let compact = references.map { $0.replacingOccurrences(of: " ", with: "") }
        func all(_ prefixes: String...) -> Bool {
            !compact.isEmpty && compact.allSatisfy { text in prefixes.contains { text.hasPrefix($0) } }
        }
        if petrol || !firmware.positions(of: "ME7.").isEmpty { return .me7 }
        if all("038906019", "DEMO906019") {
            return compact.contains { ["H", "BJ"].contains($0.dropFirst(9)) && !$0.hasPrefix("DEMO") } ? .edc15p6 : .edc15p
        }
        if all("038906012", "038906018", "028906021") { return .edc15v }
        return .unknown
    }
}
