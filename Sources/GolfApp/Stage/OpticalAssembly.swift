import SceneKit

/// Coordinates in the exported car frame in metres, with +X on the driver side.
enum OpticalAssembly: String, CaseIterable {
    case leftHead = "Phare gauche"
    case rightHead = "Phare droit"
    case leftTail = "Feu arrière gauche"
    case rightTail = "Feu arrière droit"
    case leftSide = "Répétiteur gauche"
    case rightSide = "Répétiteur droit"
    case centre = "Troisième stop"

    init?(mesh: String) {
        let lateral = mesh.contains("Repeater") || mesh.contains("_Side")
        switch mesh.prefix(while: { $0 != "_" }) {
        case "OpticFrontL": self = lateral ? .leftSide : .leftHead
        case "OpticFrontR": self = lateral ? .rightSide : .rightHead
        case "OpticBackL": self = .leftTail
        case "OpticBackR": self = .rightTail
        case "OpticCentre": self = .centre
        default: return nil
        }
    }

    private var side: CGFloat { [.rightHead, .rightTail, .rightSide].contains(self) ? -1 : 1 }
    private var lateral: Bool { self == .leftSide || self == .rightSide }
    private var rear: Bool { self == .leftTail || self == .rightTail || self == .centre }

    var centering: SCNVector3 {
        if lateral { return .init(-side * 0.804, 0.88, -0.106) }
        if self == .centre { return .init(0, -1.622, -0.636) }
        if rear { return .init(-side * 0.62, -1.82, -0.13) }
        return .init(-side * 0.55, 1.905, 0.025)
    }

    func offset(_ mesh: String) -> SCNVector3 {
        let depth: CGFloat
        if mesh.hasSuffix("_Housing") || mesh.hasSuffix("_RearCase") || mesh.hasSuffix("_SideSeal") {
            depth = -0.31
        } else if mesh.hasSuffix("_Bulb") || mesh.hasSuffix("Sockets") || mesh.hasSuffix("Socket")
            || mesh.hasSuffix("AmberCover") || mesh.hasSuffix("CapsulesCover")
        {
            depth = -0.16
        } else if mesh.hasSuffix("PrismCover") || mesh.hasSuffix("CondenserCover") || mesh.hasSuffix("H7Cap") {
            depth = 0.09
        } else if mesh.hasSuffix("Cover") || mesh.hasSuffix("_Lip") {
            depth = 0.32
        } else if mesh.hasSuffix("_HousingChrome") || mesh.hasSuffix("_Gasket")
            || mesh.hasSuffix("_Ribbing") || mesh.hasSuffix("_LowerShelf") || mesh.hasSuffix("RepeaterLip")
        {
            depth = 0.20
        } else {
            depth = 0
        }
        if lateral { return .init(side * depth * 0.28, 0, 0) }
        return .init(0, (rear ? 1 : -1) * depth * (self == .centre ? 0.46 : 1), 0)
    }

    var yaw: Double { lateral ? -Double(side) * .pi / 2 : rear ? .pi : 0 }
    var direction: Double { Double(side) }
    func distance(_ amount: Double) -> Double {
        if lateral { return 0.16 + amount * 0.16 }
        if self == .centre { return 0.46 + amount * 0.34 }
        return (rear ? 0.78 : 0.60) + amount * 0.72
    }
}
