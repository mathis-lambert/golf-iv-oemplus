import AppKit
import GolfCore
import SceneKit

/// Instrument cluster: replaces the simple one of Golf.usdz and drives it.
@MainActor final class ClusterRig {
    private var unit: ClusterUnit?
    private var lamps: ClusterIndicators?
    private var last: (twin: Twin, sample: Sample?, lamps: Set<ClusterLamp>, instruments: Configuration.Instruments)?
    private var message = ClusterPrint.Message.off, next = ClusterPrint.Message.off
    private var screen = Configuration.Instruments.small
    private var minute = ""
    private var ticking: Task<Void, Never>?
    private var checking: Task<Void, Never>?
    /// Stands for a sensor this car does not have here.
    private static let outside = 19.5

    init(model: SCNNode) {
        var old = [SCNNode]()
        var body: SCNNode?, cover: SCNNode?
        model.enumerateChildNodes { mesh, _ in
            guard mesh.geometry != nil, let object = mesh.parent, let name = object.name else { return }
            if name.hasPrefix("Cabin_Cluster_") {
                old.append(mesh)
                if name == "Cabin_Cluster_Plate" { body = object }
                if name == "Cabin_Cluster_Lens" { cover = object }
            } else if DashboardPart(mesh: name) == .gauges {
                Self.finish(mesh)
            }
        }
        guard let body else { return }
        for mesh in old { mesh.removeFromParentNode() }
        let unit = ClusterUnit(body: body, cover: cover ?? body, model: model)
        ClusterUnit.show(ClusterPrint.odometer(total: "123456", trip: "123.4"), on: unit.odometer)
        lamps = ClusterIndicators(on: unit.panel)
        self.unit = unit
    }

    isolated deinit {
        ticking?.cancel()
        checking?.cancel()
    }

    /// Moulded grain on the hood, unless its material already has one.
    private static func finish(_ mesh: SCNNode) {
        mesh.geometry?.materials = mesh.geometry!.materials.map { source in
            guard source.name == "Dash_FinePebble" || source.name == "Dash_KneeTrim", source.shaderModifiers == nil,
                let copy = source.copy() as? SCNMaterial
            else { return source }
            guard !["Visor", "ColumnLip"].contains(where: { mesh.parent?.name == "Cabin_Dash" + $0 }) else { return source }
            copy.shaderModifiers = [.surface: ClusterShaders.hood]
            return copy
        }
    }

    func apply(_ twin: Twin, sample: Sample?, lamps extra: Set<ClusterLamp>, instruments: Configuration.Instruments) {
        guard let unit else { return }
        if let last, last == (twin, sample, extra, instruments) { return }
        let before = last
        last = (twin, sample, extra, instruments)
        if before?.instruments != instruments { unit.fit(instruments) }
        let on = twin.ignition
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let start = on && before?.twin.ignition == false && !still

        if before == nil || before?.twin.ignition != on || before?.twin.night != twin.night {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = before == nil || still ? 0 : 0.35
            let night = twin.night
            unit.light(ink: on ? (night ? 1 : 0.30) : 0, crystal: on ? (night ? 0.62 : 0.85) : 0, needle: on ? (night ? 1.15 : 0.55) : 0,
                       screen: on ? (night ? 0.8 : 1.15) : 0, reflection: night ? 0.10 : 1)
            SCNTransaction.commit()
        }

        let lit = on ? Self.lit(twin, sample, extra) : []
        point(on ? sample : nil, on: on, reserve: lit.contains(.fuel), start: start, animated: before != nil && !still)
        var flashing = Set<ClusterLamp>()
        // The hazard lamps work without the key.
        let both = twin.signal == .hazard || on && extra.isSuperset(of: [.left, .right])
        if both || on && (twin.signal == .left || extra.contains(.left)) { flashing.insert(.left) }
        if both || on && (twin.signal == .right || extra.contains(.right)) { flashing.insert(.right) }
        var steady = lit.subtracting([.left, .right])
        if twin.confirmation {
            flashing = []
            steady.formUnion([.left, .right])
        }
        if instruments == .large { steady.subtract(ClusterLamp.central) }
        lamps?.apply(steady, flashing: flashing, check: start, central: instruments != .large)

        next = on ? Self.message(twin, sample, extra, lit, large: instruments == .large) : .off
        if start {
            checking?.cancel()
            show(.check, instruments)
            checking = Task { [weak self] in
                try? await Task.sleep(for: .seconds(2.4))
                if !Task.isCancelled { self?.endCheck(lamps: false) }
                try? await Task.sleep(for: .seconds(1.2))
                if !Task.isCancelled { self?.endCheck(lamps: true) }
            }
        } else if !on || checking == nil {
            checking?.cancel()
            checking = nil
            lamps?.settle()
            show(next, instruments)
        }
        keepTime(on)
    }

    /// The self-test keeps running while the measurements move.
    private func endCheck(lamps finished: Bool) {
        if let last { show(next, last.instruments) }
        guard finished else { return }
        lamps?.settle()
        checking = nil
    }

    private func point(_ sample: Sample?, on: Bool, reserve: Bool, start: Bool, animated: Bool) {
        let rpm = min(ClusterPrint.topRevs, max(0, sample?.rpm ?? 0)) / ClusterPrint.topRevs
        let speed = min(ClusterPrint.topSpeed, max(0, sample?.speed ?? 0)) / ClusterPrint.topSpeed
        let coolant = (min(130, max(50, sample?.coolant ?? 50)) - 50) / 80
        let fuel = on ? (reserve ? 0.05 : 0.75) : 0
        for (key, share, range) in [
            ("RPM", rpm, ClusterPrint.sweep), ("Speed", speed, ClusterPrint.sweep), ("Coolant", coolant, ClusterPrint.gaugeSweep),
            ("Fuel", fuel, ClusterPrint.gaugeSweep),
        ] { unit?.needles[key]?.go(to: share * range, full: start ? range : nil, animated: animated, on: on) }
    }

    private static func lit(_ twin: Twin, _ sample: Sample?, _ extra: Set<ClusterLamp>) -> Set<ClusterLamp> {
        var lit = extra
        // Ignition on, engine stopped: no oil pressure, no charge.
        if (sample?.rpm ?? 0) < 400 { lit.formUnion([.oil, .battery]) }
        if (sample?.coolant ?? 0) >= 115 { lit.insert(.temperature) }
        if twin.beam == .high { lit.insert(.beam) }
        if twin.rearFog { lit.insert(.rearFog) }
        if Door.allCases.contains(where: { twin[$0] > 0 }) { lit.insert(.door) }
        return lit
    }

    private static func message(_ twin: Twin, _ sample: Sample?, _ extra: Set<ClusterLamp>, _ lit: Set<ClusterLamp>, large: Bool) -> ClusterPrint.Message {
        let open = Door.allCases.map { twin[$0] > 0 }
        if open.contains(true) { return .doors(open) }
        if large {
            // The large screen replaces the lamps of the window.
            let texts: [(ClusterLamp, String)] = [
                (.temperature, "MOTEUR CHAUD"), (.oil, "PRESSION HUILE"), (.pads, "PLAQUETTES USEES"), (.fuel, "RESERVE CARBURANT"), (.washer, "NIVEAU LAVE-GLACE"),
            ]
            // Oil pressure is only a fault once the engine turns.
            if let (lamp, text) = texts.first(where: { ($0.0 == .oil ? extra : lit).contains($0.0) }) { return .warning(lamp, text) }
        }
        if extra.contains(.display) { return .radio("RADIO FM", "101,5") }
        if let speed = sample?.speed, speed >= 1 { return .speed(Int(speed.rounded()), outside: outside) }
        return .idle(outside: outside)
    }

    private func show(_ next: ClusterPrint.Message, _ instruments: Configuration.Instruments) {
        guard instruments != .plain, next != message || instruments != screen, let unit else { return }
        message = next
        screen = instruments
        ClusterUnit.show(ClusterPrint.matrix(next, large: instruments == .large), on: unit.matrix)
    }

    /// One redraw a minute while the ignition is on, none otherwise.
    private func keepTime(_ on: Bool) {
        guard on else {
            ticking?.cancel()
            ticking = nil
            return
        }
        guard ticking == nil else { return }
        tell()
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                let second = Calendar.current.component(.second, from: .now)
                try? await Task.sleep(for: .seconds(60.2 - Double(second)))
                if !Task.isCancelled { self?.tell() }
            }
        }
    }
    private func tell() {
        let now = Calendar.current.dateComponents([.hour, .minute], from: .now)
        let text = String(format: "%d:%02d", now.hour ?? 0, now.minute ?? 0)
        guard text != minute, let unit else { return }
        minute = text
        ClusterUnit.show(ClusterPrint.clock(text), on: unit.clock)
    }
}
