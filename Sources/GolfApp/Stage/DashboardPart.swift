import SceneKit

/// Centres in the Blender chassis frame. The inspection view looks from inside the car.
enum DashboardPart: String, CaseIterable {
    case panel = "Planche de bord"
    case gauges = "Combiné et casquette"
    case glovebox = "Boîte à gants"
    case center = "Aérateurs centraux"
    case switches = "Interrupteurs centraux"
    case left = "Aérateur conducteur"
    case right = "Aérateur passager"

    var centerPoint: SCNVector3 {
        switch self {
        case .panel: .init(0, -0.5, 0.758)
        case .gauges: .init(0.320, -0.415, 0.884)
        case .glovebox: .init(-0.350, -0.465, 0.644)
        case .center: .init(0, -0.401, 0.837)
        case .switches: .init(0, -0.385, 0.7845)
        case .left: .init(0.596, -0.380, 0.844)
        case .right: .init(-0.596, -0.402, 0.833)
        }
    }

    var distance: Double {
        switch self {
        case .panel: 2.15
        case .gauges: 0.63
        case .glovebox: 0.64
        case .center: 0.315
        case .switches: 0.285
        case .left, .right: 0.245
        }
    }

    init?(mesh: String) {
        guard mesh.hasPrefix("Cabin_") else { return nil }
        let part = mesh.dropFirst(6)
        if part.hasPrefix("Air") {
            self = .center
        } else if ["SwitchFrame", "SwitchBack", "SwitchBlank", "SeatHeat_", "Hazard", "Traction", "Demist"]
            .contains(where: part.hasPrefix)
        {
            self = .switches
        } else if part.hasPrefix("DashOutletL") {
            self = .left
        } else if part.hasPrefix("DashOutletR") {
            self = .right
        } else if ["DashGlove", "DashLock", "DashPull"].contains(where: part.hasPrefix) {
            self = .glovebox
        } else if ["Cluster_", "DashVisor", "DashColumnLip", "DashBinnacle", "DashCluster"].contains(
            where: part.hasPrefix)
        {
            self = .gauges
        } else if [
            "Dash", "Fascia", "Inlay", "Switch", "SeatRoller", "SeatGrip", "SeatHeat",
            "ClimatePrintSwitches", "Cup", "Gamma_", "Radio_", "Climatronic_", "Manual_",
        ]
        .contains(where: part.hasPrefix) {
            self = .panel
        } else {
            return nil
        }
    }

    func displacement(for name: String) -> SCNVector3 {
        switch self {
        case .panel: return .init(0, 0, 0)
        case .gauges:
            if name.contains("Visor") { return .init(0, -0.02, 0.14) }
            if name.contains("ColumnLip") { return .init(0, 0, -0.05) }
            if name.contains("Binnacle") || name.contains("Cowl") { return .init(0, -0.14, 0) }
            if name.contains("Lens") { return .init(0, 0.18, 0) }
            return .init(0, 0, 0)
        case .glovebox:
            if name.contains("Latch") || name.contains("Lock") { return .init(0, 0.14, 0) }
            if name.contains("Door") || name.contains("Pull") { return .init(0, 0.06, 0) }
            return .init(0, 0, 0)
        case .switches:
            if name.hasPrefix("Cabin_SwitchBack") { return .init(0, -0.055, 0) }
            if name.hasPrefix("Cabin_SwitchFrame") { return SCNVector3Zero }
            // The left end of the row is +X in the chassis frame.
            let x: Double
            if name.hasPrefix("Cabin_SeatHeat_Left") || name == "Cabin_SwitchBlankL" {
                x = 0.026
            } else if name.hasPrefix("Cabin_SeatHeat_Right") || name == "Cabin_SwitchBlankR" {
                x = -0.026
            } else if name.hasPrefix("Cabin_Traction") {
                x = 0.012
            } else if name.hasPrefix("Cabin_Demist") {
                x = -0.012
            } else {
                x = 0
            }
            // Moulded dots and painted symbols stay on their respective buttons.
            if name.hasPrefix("Cabin_HazardPrint")
                || name.hasSuffix("Lens") || name.hasSuffix("Wheel")
            {
                return .init(x, 0.076, 0)
            }
            return .init(x, 0.034, 0)
        case .center, .left, .right:
            if name.contains("Throat") || name.contains("Well") { return .init(0, -0.065, 0) }
            if name.contains("Guide") { return .init(0, -0.03, 0) }
            if name.contains("Cassette") || name.contains("Regulator") { return .init(0, 0.024, 0) }
            return .init(0, 0.068, 0)
        }
    }

    @MainActor func place(
        _ camera: SCNNode, model: SCNNode, rotation: Double, elevation: Double,
        range: Double, fraction: Double
    ) {
        camera.camera?.projectionDirection = .vertical
        camera.camera?.fieldOfView = 35
        model.parent?.eulerAngles.y = .pi + rotation + 0.75
        let center = model.convertPosition(centerPoint, to: nil)
        let distance = self.distance * (range / 6.3 + fraction * 0.70)
        camera.position = .init(
            center.x, center.y + (elevation - 1.65 + 0.17) * distance * 0.32,
            center.z + distance)
        camera.look(at: center, up: .init(0, 1, 0), localFront: .init(0, 0, -1))
    }
}
