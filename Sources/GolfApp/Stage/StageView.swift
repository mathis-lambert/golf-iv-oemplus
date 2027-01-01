import GolfCore
import SceneKit
import SwiftUI

/// Loads the car once, then keeps a single scene for the whole life of the window.
struct StageView: View {
    let stage: StageModel
    let build: Configuration
    @AppStorage("studioQuality") private var quality = StudioQuality.standard
    @State private var source: SCNScene?

    var body: some View {
        ZStack {
            Theme.floor
            if let source {
                Render(source: source, stage: stage, build: build, quality: quality, twin: stage.twin,
                       assembly: stage.assembly, shot: stage.shot, covered: stage.covered, pins: stage.pins,
                       lamps: stage.lamps, needles: stage.needles)
                    .id(quality)
            }
        }
        .task(id: stage.attempt) {
            guard source == nil else { return }
            stage.loading = .reading
            do {
                let template = try await ModelSource.shared.load()
                guard !Task.isCancelled else { return }
                stage.loading = .lighting
                source = template
            } catch { stage.loading = .failed(error.localizedDescription) }
        }
    }

    /// Every value read by the scene is a property, so SwiftUI calls `updateNSView` when one changes.
    private struct Render: NSViewRepresentable {
        let source: SCNScene
        let stage: StageModel
        let build: Configuration
        let quality: StudioQuality
        let twin: Twin
        let assembly: AssemblyState
        let shot: Shot
        let covered: Double
        let pins: [Pin]
        let lamps: Set<ClusterLamp>
        let needles: Sample?

        func makeCoordinator() -> StudioScene { StudioScene() }
        func makeNSView(context: Context) -> StudioView {
            let view = StudioView()
            view.backgroundColor = NSColor(white: 0.86, alpha: 1)
            view.preferredFramesPerSecond = quality == .fast || ProcessInfo.processInfo.isLowPowerModeEnabled ? 60 : 120
            view.rendersContinuously = false
            view.stage = stage
            stage.view = view
            let scene = context.coordinator
            let opening = stage.loading != .ready
            // Textures and shaders go to the graphics chip before the door opens.
            scene.mountGently(source, on: view, quality: quality) {
                view.ready()
                guard opening, let content = view.scene else { return }
                view.prepare([content]) { _ in
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(0.3))
                        stage.loading = .ready
                    }
                }
            }
            view.rig = CameraRig(view: view, stage: stage)
            return view
        }
        func updateNSView(_ view: StudioView, context: Context) {
            // Before anything changes, so that the old view fades into the new one.
            if view.rig?.cuts(to: shot) == true { view.dissolve() }
            context.coordinator.refresh(build: build, twin: twin, assembly: assembly, lamps: lamps, needles: needles)
            view.rig?.go(to: shot, spread: assembly.fraction, covered: covered, pins: pins)
        }
        static func dismantleNSView(_ view: StudioView, coordinator: StudioScene) { view.rig?.stop() }
    }
}

/// Follows the requested shot with a short, damped movement, then sleeps until the next one.
@MainActor final class CameraRig: NSObject {
    private weak var view: StudioView?
    private let stage: StageModel
    private var link: CADisplayLink?
    private var goal = Shot.hero
    private var now = Shot.hero
    /// How fast each value moves, so that a new goal bends the flight instead of restarting it.
    private var pace = [Double](repeating: 0, count: 9)
    private var spread = 0.0
    private var spreadGoal = 0.0
    private var shift = 0.0
    private var shiftGoal = 0.0
    private var pins = [Pin]()
    private var placed = false
    private var last: CFTimeInterval = 0
    private var size = CGSize.zero

    init(view: StudioView, stage: StageModel) {
        self.view = view
        self.stage = stage
    }

    /// Between the cabin and the outside there is no way through the bodywork.
    func cuts(to shot: Shot) -> Bool { placed && now.inside != shot.inside }

    func go(to shot: Shot, spread: Double, covered: Double, pins: [Pin]) {
        goal = shot
        spreadGoal = spread
        shiftGoal = covered
        self.pins = pins
        // The shortest way round.
        goal.yaw = now.yaw + remainder(shot.yaw - now.yaw, 2 * .pi)
        if placed, now.inside != goal.inside {
            now = goal
            pace = pace.map { _ in 0 }
            if goal.inside { now.field += 9 } else { now.distance *= 1.22 }
        }
        if !placed || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion { settle() }
        wake()
    }

    /// The picture follows the edge of the window without waiting for the next tick.
    func resized() { if placed { place() }; wake() }
    func stop() { link?.invalidate(); link = nil }

    /// Skips the rest of the flight.
    func settle() {
        now = goal
        pace = pace.map { _ in 0 }
        spread = spreadGoal
        shift = shiftGoal
        placed = true
        place()
    }

    private func wake() {
        guard let view else { return }
        if link == nil {
            link = view.displayLink(target: self, selector: #selector(tick(_:)))
            link?.add(to: .main, forMode: .common)
        }
        if link?.isPaused != false || last == 0 { last = CACurrentMediaTime() }
        link?.isPaused = false
    }

    @objc private func tick(_ link: CADisplayLink) {
        let time = CACurrentMediaTime()
        let step = min(0.05, max(0.001, time - last))
        last = time
        // Fast enough to follow a hand, slow enough to see the camera travel.
        let pull = 8.5, fade = exp(-pull * step)
        // Spring without overshoot, exact for any length of step.
        func move(_ value: inout Double, to goal: Double, _ slot: Int) {
            let gap = value - goal, push = pace[slot] + pull * gap
            value = goal + (gap + push * step) * fade
            pace[slot] = (pace[slot] - pull * push * step) * fade
        }
        for axis in 0..<3 { move(&now.target[axis], to: goal.target[axis], axis) }
        move(&now.yaw, to: goal.yaw, 3)
        move(&now.pitch, to: goal.pitch, 4)
        move(&now.distance, to: goal.distance, 5)
        move(&now.field, to: goal.field, 6)
        move(&spread, to: spreadGoal, 7)
        move(&shift, to: shiftGoal, 8)
        let rest =
            simd_length(goal.target - now.target) + abs(goal.yaw - now.yaw) + abs(goal.pitch - now.pitch)
            + abs(goal.distance - now.distance) + abs(goal.field - now.field) / 30 + abs(spreadGoal - spread)
            + abs(shiftGoal - shift)
        if rest < 0.0008, pace.allSatisfy({ abs($0) < 0.02 }) {
            now = goal
            pace = pace.map { _ in 0 }
            spread = spreadGoal
            shift = shiftGoal
            link.isPaused = true
        }
        place()
    }

    private func place() {
        guard let view, let node = view.pointOfView, let camera = node.camera, view.bounds.width > 10 else { return }
        var shot = now
        let aspect = view.bounds.width / view.bounds.height
        if !shot.inside {
            shot.distance += spread * 2.6 * min(1, shot.distance / 6)
            shot.target.y += spread * 0.2
            // The whole car stays visible beside the page.
            // Brought in step by step: a threshold would make the car jump on the way.
            let whole = min(1, max(0, (shot.distance - 3.6) / 2.2))
            shot.distance *= 1 + (max(1, 1.22 / (aspect * (1 - shift))) - 1) * whole * whole * (3 - 2 * whole)
        }
        let eye = shot.eye
        node.simdPosition = SIMD3<Float>(eye)
        node.simdLook(at: SIMD3<Float>(shot.target), up: [0, 1, 0], localFront: [0, 0, -1])
        camera.projectionDirection = .vertical
        camera.fieldOfView = shot.field
        // Slides the picture sideways, so the car stays in the middle of what the page leaves free.
        let half = tan(shot.field * .pi / 360)
        camera.projectionTransform = PhotoBooth.projection(half: half, aspect: aspect, shift: shift, near: camera.zNear, far: camera.zFar)
        project(eye: eye, node: node, half: half, aspect: aspect, size: view.bounds.size)
    }

    private func project(eye: SIMD3<Double>, node: SCNNode, half: Double, aspect: Double, size: CGSize) {
        guard !pins.isEmpty else {
            if !stage.points.isEmpty { stage.points = [:] }
            return
        }
        var points = [String: CGPoint]()
        for pin in pins {
            let local = node.simdConvertPosition(SIMD3<Float>(pin.anchor), from: nil)
            guard local.z < -0.05 else { continue }
            let depth = Double(-local.z)
            let x = Double(local.x) / (depth * half * aspect) + shift
            let y = Double(local.y) / (depth * half)
            points[pin.id] = CGPoint(x: (x + 1) / 2 * size.width, y: (1 - y) / 2 * size.height)
        }
        if points != stage.points { stage.points = points }
    }
}

final class StudioView: SCNView {
    weak var stage: StageModel?
    var rig: CameraRig?
    private var travelled = 0.0
    private var probed: CFTimeInterval = 0

    override var acceptsFirstResponder: Bool { false }

    /// Fades what is on screen into what comes next.
    func dissolve() { change?.run() }
    private(set) var change: Dissolve?
    func ready() { change = Dissolve(view: self); change?.warm() }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        rig?.resized()
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    override func scrollWheel(with event: NSEvent) {
        stage?.zoom(event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.03 : 0.4))
    }
    override func magnify(with event: NSEvent) { stage?.zoom(event.magnification * 9) }

    override func mouseDown(with event: NSEvent) { travelled = 0 }
    override func mouseDragged(with event: NSEvent) {
        travelled += abs(event.deltaX) + abs(event.deltaY)
        guard travelled > 3 else { return }
        stage?.hovered = nil
        NSCursor.closedHand.set()
        stage?.drag(CGSize(width: event.deltaX, height: event.deltaY))
    }
    override func mouseUp(with event: NSEvent) {
        NSCursor.arrow.set()
        guard travelled <= 3, let stage, let part = part(at: convert(event.locationInWindow, from: nil)) else { return }
        stage.operate(part)
    }
    override func mouseMoved(with event: NSEvent) {
        guard let stage else { return }
        let time = CACurrentMediaTime()
        let point = convert(event.locationInWindow, from: nil)
        // The label follows every move, the search for the part does not have to.
        if stage.hovered != nil { stage.pointer = CGPoint(x: point.x, y: bounds.height - point.y) }
        guard time - probed > 0.04 else { return }
        probed = time
        let found = part(at: point)
        if stage.hovered != found {
            stage.hovered = found
            (found == nil ? NSCursor.arrow : .pointingHand).set()
        }
        if found != nil { stage.pointer = CGPoint(x: point.x, y: bounds.height - point.y) }
    }
    override func mouseExited(with event: NSEvent) { stage?.hovered = nil }

    func part(at point: CGPoint) -> Part? {
        guard stage?.assembly.active != true,
            let node = hitTest(point, options: [.ignoreHiddenNodes: true, .categoryBitMask: Fusion.pointer, .searchMode: SCNHitTestSearchMode.closest.rawValue])
                .first?.node
        else { return nil }
        let name = node.parent?.name ?? node.name ?? ""
        if name.hasPrefix("OpticCentre") { return .tailLamp }
        if name.hasPrefix("OpticBack") || name.hasPrefix("TailLight") { return .tailLamp }
        if name.contains("Repeater") || name.contains("SideCover") { return .indicator }
        if name.hasPrefix("OpticFront") || name.hasPrefix("Headlight") { return .headlamp }
        if name.hasPrefix("Cabin_Hazard") { return .hazard }
        if name.hasPrefix("Cabin_Cluster") { return .cluster }
        if name.hasPrefix("Cabin_Map") { return .dome }
        if name.hasPrefix("Cabin_Wheel") { return .wheelRim }
        if name.hasPrefix("Wiper") || name.hasPrefix("WindscreenFront") { return .wiper }
        if ["Star_", "Six_", "Mesh_", "Aristo_"].contains(where: name.hasPrefix) { return .wheel }
        return DoorRig.hit(node).map(Part.door)
    }
}
