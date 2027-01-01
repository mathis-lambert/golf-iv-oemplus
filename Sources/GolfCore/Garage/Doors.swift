public enum Door: String, CaseIterable, Sendable {
    case fl, fr, rl, rr
    public var front: Bool { self == .fl || self == .fr }
    public var left: Bool { self == .fl || self == .rl }
    public var limit: Int { front ? 63 : 58 }

    public var title: String {
        switch self {
        case .fl: "Conducteur"
        case .fr: "Passager"
        case .rl: "Arrière gauche"
        case .rr: "Arrière droite"
        }
    }
}

extension Twin {
    public subscript(door: Door) -> Int {
        get { max(0, min(door.limit, openings?[door.rawValue] ?? 0)) }
        set {
            var angles = openings ?? [:]
            angles[door.rawValue] = newValue > 0 ? min(newValue, door.limit) : nil
            openings = angles.isEmpty ? nil : angles
        }
    }

    mutating func moveDoor(_ key: String, _ value: String) -> Bool {
        guard let door = Door(rawValue: String(key.dropFirst(5))),
            let angle = Int(value), (0...door.limit).contains(angle)
        else { return false }
        self[door] = angle
        return true
    }
}
