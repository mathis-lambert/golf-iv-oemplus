import GolfCore
import SwiftUI

/// A marker held on a point of the car.
struct Pin: Identifiable, Equatable {
    enum Tone { case fault, watch, good, info }
    let id: String
    let title: String
    let anchor: SIMD3<Double>
    let tone: Tone
    /// Only a dot to click, its name comes with the pointer.
    var spot = false
}

/// What the pointer is over.
enum Part: Equatable {
    case door(Door), headlamp, tailLamp, indicator, wheel, wiper, cluster, hazard, dome, wheelRim

    /// The part itself, above what a click does.
    @MainActor func name(_ stage: StageModel, _ build: Configuration) -> String {
        switch self {
        case .door(let door): door.title
        case .headlamp: "Phares"
        case .tailLamp: "Feux arrière"
        case .indicator: "Clignotants"
        case .hazard: "Bouton de détresse"
        case .wheel: "\(build.rims.name), \(build.fitment.alternate ? build.rims.tyre(alternate: true).label : build.rims.tyre(alternate: false).label)"
        case .wiper: "Pare-brise"
        case .cluster: "Combiné d’instruments"
        case .dome: "Plafonnier"
        case .wheelRim: "Volant " + (build.wheel == 1 ? "4 branches" : "3 branches")
        }
    }
    @MainActor func label(_ stage: StageModel) -> String {
        switch self {
        case .door(let door): stage.twin[door] > 0 ? "Fermer la porte" : "Ouvrir la porte"
        case .headlamp:
            switch stage.twin.beam {
            case .off: "Allumer les veilleuses"
            case .parking: "Passer en croisement"
            case .low: "Passer en route"
            case .high: "Éteindre les phares"
            }
        case .tailLamp: stage.twin.brakes ? "Relâcher le frein" : "Appuyer sur le frein"
        case .indicator, .hazard: stage.twin.signal == .off ? "Allumer les feux de détresse" : "Éteindre les feux de détresse"
        case .wheel: "Choisir les jantes"
        case .wiper: stage.twin.sweep == .off ? "Lancer les essuie-glaces" : "Arrêter les essuie-glaces"
        case .cluster: stage.twin.ignition ? "Couper le contact" : "Mettre le contact"
        case .dome: stage.twin.cabin ? "Éteindre le plafonnier" : "Allumer le plafonnier"
        case .wheelRim: "Changer de volant"
        }
    }
}

/// The car, always on screen. Pages say where to look, the owner keeps the hand on the view.
@Observable @MainActor
final class StageModel {
    var twin = Twin()
    var assembly = AssemblyState()
    var pins = [Pin]()
    var lamps: Set<ClusterLamp> = []
    var needles: Sample?
    /// Every lamp is being shown in turn.
    var parading = false
    @ObservationIgnored var playing: Task<Void, Never>?
    /// Share of the width hidden by the page on the left.
    var covered = 0.0
    var hovered: Part?
    var pointer = CGPoint.zero
    /// Frame of the picture, while the photo page is open.
    var framing: Framing?
    var flash = 0
    @ObservationIgnored weak var view: StudioView?
    /// A narrower frame steps back, so that it still holds the car.
    func frame(_ aspect: Double) {
        if let view, let old = framing, !shot.inside {
            let room = view.bounds.size, next = Framing(aspect: aspect)
            shot.distance = max(2.1, min(14, shot.distance * old.rect(size: room, covered: covered).width / next.rect(size: room, covered: covered).width))
        }
        framing = Framing(aspect: aspect)
    }
    func shoot() -> NSBitmapImageRep? {
        guard let view, let framing else { return nil }
        return PhotoBooth.shoot(view, framing: framing, covered: covered)
    }
    func toggleNight() {
        twin.night.toggle()
        if twin.night, twin.beam == .off { twin.beam = .low }
    }
    func board() { look(twin.inside ? .hero : .driver) }
    /// Picture of the car as it stands on screen, for a printed page.
    func portrait() -> NSImage? {
        guard let view, let picture = PhotoBooth.shoot(view, framing: Framing(), covered: covered, long: 1600), let image = picture.cgImage else { return nil }
        return NSImage(cgImage: image, size: picture.size)
    }
    /// The camera goes there by itself. Dragging starts from it.
    private(set) var shot = Shot([0, 0.62, 0], yaw: 1.5, pitch: 0.3, distance: 11)
    private(set) var home = Shot.hero
    /// Position of each pin, refreshed while the camera moves.
    var points = [String: CGPoint]()
    /// What the owner waits for when the app opens.
    enum Loading: Equatable { case reading, lighting, ready, failed(String) }
    var loading = Loading.reading {
        didSet { if loading == .ready, oldValue != .ready { shot = home; greet() } }
    }
    var attempt = 0
    /// Two flashes, like a car that recognises its key.
    func greet() {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, twin.signal == .off else { return }
        Task {
            try? await Task.sleep(for: .seconds(1.3))
            guard twin.signal == .off else { return }
            twin.signal = .hazard
            try? await Task.sleep(for: .seconds(1.45))
            if twin.signal == .hazard { twin.signal = .off }
        }
    }
    @ObservationIgnored var tap: (Part) -> Void = { _ in }
    var moved: Bool { loading == .ready && shot != home }

    func look(_ next: Shot) {
        home = next
        if loading == .ready { shot = next }
        if twin.inside != next.inside { twin.inside = next.inside }
    }
    func recenter() { shot = home }

    func drag(_ delta: CGSize) {
        shot.yaw -= delta.width / (shot.inside ? 420 : 170)
        let pitch = shot.pitch + delta.height / (shot.inside ? 520 : 260)
        shot.pitch = shot.inside ? max(-0.7, min(1.1, pitch)) : max(-0.02, min(1.25, pitch))
    }
    func zoom(_ delta: Double) {
        if shot.inside {
            shot.field = max(18, min(74, shot.field - delta * 6))
        } else {
            shot.distance = max(min(2.1, home.distance * 0.4), min(11, shot.distance * (1 - delta * 0.11)))
        }
    }

    func operate(_ part: Part) {
        switch part {
        case .door(let door): twin[door] = twin[door] > 0 ? 0 : door.limit
        case .headlamp:
            twin.beam = switch twin.beam {
            case .off: .parking
            case .parking: .low
            case .low: .high
            case .high: .off
            }
        case .tailLamp: twin.brakes.toggle()
        case .indicator, .hazard: twin.signal = twin.signal == .off ? .hazard : .off
        case .wiper: twin.sweep = twin.sweep == .off ? .normal : .off
        case .cluster: twin.ignition.toggle()
        case .dome: twin.cabin.toggle()
        case .wheel, .wheelRim: break
        }
        tap(part)
    }

    /// Lights off, doors closed, nothing exploded.
    func rest() {
        playing?.cancel()
        let inside = twin.inside, night = twin.night
        twin = Twin()
        twin.inside = inside
        twin.night = night
        if night { twin.beam = .low }
        assembly = AssemblyState()
        lamps = []
        needles = nil
    }
}
