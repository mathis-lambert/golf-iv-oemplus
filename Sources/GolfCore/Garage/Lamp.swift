/// One independently driven filament or emitter in the Golf IV study.
public struct Lamp: Hashable, CaseIterable, Sendable {
    public enum Side: String, Sendable { case left, right, centre }
    public enum Function: String, CaseIterable, Sendable {
        case position, dipped, main, fog, frontIndicator, repeater
        case tail, brake, reverse, rearIndicator, rearFog

        public var front: Bool {
            switch self {
            case .position, .dipped, .main, .fog, .frontIndicator, .repeater: true
            default: false
            }
        }

        public var indicator: Bool {
            self == .frontIndicator || self == .rearIndicator || self == .repeater
        }
    }

    public enum State: String, Sendable { case off, steady, flashing }

    public let side: Side
    public let function: Function
    public var id: String { side.rawValue + "." + function.rawValue }

    /// Left-hand drive, single rear fog lamp, centre stop on the hatch.
    public static let allCases: [Lamp] = Function.allCases.flatMap { function in
        let sides: [Side] =
            switch function {
            case .rearFog: [.left]
            case .brake: [.left, .centre, .right]
            default: [.left, .right]
            }
        return sides.map { Lamp(side: $0, function: function) }
    }

    public var mesh: String {
        if side == .centre { return "OpticCentre_Brake" }
        let base = function.front ? "OpticFront" : "OpticBack"
        let name = function.rawValue
        return base + (side == .left ? "L_" : "R_") + name.prefix(1).uppercased() + name.dropFirst()
    }

    public func state(in vehicle: Twin) -> State {
        if let lit = vehicle.lamps[id] { return lit ? .steady : .off }
        let lit: Bool
        switch function {
        case .frontIndicator, .rearIndicator, .repeater:
            if vehicle.confirmation { return .steady }
            let signal = vehicle.signal
            let active = signal == .hazard || signal == (side == .left ? .left : .right)
            return active ? .flashing : .off
        case .dipped: lit = vehicle.beam == .low || vehicle.beam == .high
        case .main: lit = vehicle.beam == .high
        case .position, .tail: lit = vehicle.beam != .off
        case .fog: lit = vehicle.fog
        case .brake: lit = vehicle.brakes
        case .reverse: lit = vehicle.reverse
        case .rearFog: lit = vehicle.rearFog
        }
        return lit ? .steady : .off
    }
}
