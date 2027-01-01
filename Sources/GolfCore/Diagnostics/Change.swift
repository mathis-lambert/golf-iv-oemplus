import Foundation

/// One write, always preceded by a backup and followed by a new reading.
public enum Change: Codable, Equatable, Hashable, Sendable {
    case adaptation(channel: Int, value: Int)
    case coding(Int)
}

/// Values of one control unit before it was changed.
public struct UnitBackup: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let date: Date
    public let address: String
    public let identity: String
    public let coding: Int?
    public let channels: [Int: Int]
    /// Made on the demonstration car.
    public let demo: Bool

    public init(address: String, identity: String, coding: Int?, channels: [Int: Int], demo: Bool, date: Date = .now) {
        id = UUID()
        self.date = date
        self.address = address
        self.identity = identity
        self.coding = coding
        self.channels = channels
        self.demo = demo
    }
    public var module: Module? { Module.allCases.first { $0.id == address } }

    public var changes: [Change] {
        channels.sorted { $0.key < $1.key }.map { .adaptation(channel: $0.key, value: $0.value) }
            + (coding.map { [.coding($0)] } ?? [])
    }
}

public enum WriteError: LocalizedError, Equatable, Sendable {
    case protected, range, identity, workshop, mismatch(expected: Int, found: Int)
    public var errorDescription: String? {
        switch self {
        case .protected: "Cette valeur est protégée. L’app ne l’écrit pas."
        case .range: "Valeur hors limites."
        case .identity: "Le calculateur ne correspond pas à celui de la sauvegarde. Rien n’a été écrit."
        case .workshop: "Le calculateur ne donne pas son codage ou son code atelier. Sans copie exacte, l’app n’écrit rien."
        case .mismatch(let expected, let found):
            "Le calculateur a gardé \(found) au lieu de \(expected). Relis la valeur avant de continuer."
        }
    }
}

extension ControlUnit {
    /// Reads the present value of everything about to change.
    public func backup(_ module: Module, for changes: [Change], demo: Bool) throws -> UnitBackup {
        var channels = [Int: Int]()
        for case .adaptation(let channel, _) in changes {
            guard let number = UInt8(exactly: channel) else { throw WriteError.range }
            channels[channel] = try adaptation(number)
        }
        let coded = changes.contains { if case .coding = $0 { true } else { false } }
        if coded, coding == nil { throw WriteError.workshop }
        return UnitBackup(address: module.id, identity: identity, coding: coded ? coding : nil, channels: channels, demo: demo)
    }

    /// Writes one change and checks it with a new reading.
    public func apply(_ change: Change, to module: Module, expecting identity: String) throws {
        guard self.identity == identity else { throw WriteError.identity }
        switch change {
        case .adaptation(let channel, let value):
            guard module.allowed.contains(.adaptation), !module.protects(channel: channel) else {
                throw WriteError.protected
            }
            guard let number = UInt8(exactly: channel), (0...65_535).contains(value) else { throw WriteError.range }
            guard try testAdaptation(number, value) == value else { throw LinkError.refused }
            _ = try saveAdaptation(number, value)
            let found = try adaptation(number)
            guard found == value else { throw WriteError.mismatch(expected: value, found: found) }
        case .coding(let value):
            guard module.allowed.contains(.coding) else { throw WriteError.protected }
            guard (0...32_767).contains(value) else { throw WriteError.range }
            try write(coding: value)
            guard coding == value else { throw WriteError.mismatch(expected: value, found: coding ?? 0) }
        }
    }
}
