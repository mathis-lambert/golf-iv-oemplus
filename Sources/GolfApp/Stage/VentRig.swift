import GolfCore
import SceneKit

/// Each cassette carries its six slats. Vertical guides and valves have separate axes.
@MainActor struct VentRig {
    private struct Outlet {
        var pitch = [SCNNode]()
        var yaw = [SCNNode]()
        var wheel = [SCNNode]()
    }
    private var parts = [Airflow.Zone: Outlet]()
    private var previous = Airflow()

    mutating func register(_ node: SCNNode, name: String) {
        let zone: Airflow.Zone
        if name.hasPrefix("DashOutletL") {
            zone = .driver
        } else if name.hasPrefix("DashOutletR") {
            zone = .passenger
        } else if name.hasPrefix("Air") {
            zone = .center
        } else {
            return
        }
        if name.contains("Cassette") { parts[zone, default: Outlet()].pitch.append(node) }
        if name.contains("Guide") { parts[zone, default: Outlet()].yaw.append(node) }
        if name.contains("Regulator") { parts[zone, default: Outlet()].wheel.append(node) }
    }

    mutating func apply(_ flow: Airflow) {
        guard previous != flow else { return }
        for (zone, outlet) in parts where flow[zone] != previous[zone] {
            let pose = flow[zone]
            for node in outlet.pitch { node.eulerAngles.x = pose.pitch * .pi / 180 }
            for node in outlet.yaw { node.eulerAngles.z = pose.yaw * .pi / 180 }
            for node in outlet.wheel { node.eulerAngles.x = pose.opening * .pi / 180 }
        }
        previous = flow
    }
}
