import GolfCore
import SceneKit
import SwiftUI

enum StudioQuality: String, CaseIterable {
    case fast = "Fluide"
    case standard = "Équilibré"
    case detail = "Détail"

    func castsShadow(_ node: SCNNode) -> Bool {
        guard self != .fast, let geometry = node.geometry else { return false }
        if self == .detail { return true }
        let name = node.parent?.name ?? ""
        if name.hasPrefix("Cabin_") && !name.contains("_Seat") { return false }
        return geometry.boundingSphere.radius > 0.165 && !name.contains("Windows")
            && !name.contains("Windscreen")
    }
}

@MainActor final class StudioScene {
    var doors: DoorRig?
    var tyres: [(SCNNode, String, Bool)] = []
    var shell: SCNNode?
    var cockpit: CabinRig?
    var steering: WheelRig?
    var cluster: ClusterRig?
    var assembly: Assembly?
    var actuators: Actuators?
    var spill: FloorLighting?
    var backdrop: StudioBackdrop?
    var materials: CarMaterials?
    var fusion: Fusion?
    var lighting: GarageLighting?
    var groups = [String: [SCNNode]]()
    var last: Configuration?
    weak var lens: SCNCamera?
    func apply(_ config: Configuration) {
        guard last != config else { return }
        var visible = config.visible
        if config.trim { visible.insert(config.five ? "FiveStrip" : "ThreeStrip") }
        for (name, nodes) in groups {
            for node in nodes { node.isHidden = !visible.contains(name) }
        }
        for (node, tag, alt) in tyres {
            node.isHidden = tag != config.rims.tag || config.fitment.alternate != alt
        }
        materials?.apply(config)
        last = config
    }

    private struct Request: Equatable {
        let build: Configuration, twin: Twin, assembly: AssemblyState, lamps: Set<ClusterLamp>
        var needles: Sample?
    }
    private var shown: Request?
    private var mounted = false
    private var waiting: Request?

    func refresh(build: Configuration, twin: Twin, assembly state: AssemblyState, lamps: Set<ClusterLamp>, needles: Sample?) {
        // Also called for every step of the camera.
        let request = Request(build: build, twin: twin, assembly: state, lamps: lamps, needles: needles)
        guard mounted else { waiting = request; return }
        guard request != shown else { return }
        var still = request
        still.needles = shown?.needles
        let gauges = still == shown
        shown = request
        // One wait for the picture being drawn, instead of one for each part that changes.
        SCNTransaction.lock()
        defer { SCNTransaction.unlock() }
        // While driving, only the needles change.
        if gauges { cluster?.apply(twin, sample: needles, lamps: lamps, instruments: build.instruments ?? .small); return }
        let pose = twin.inside ? AssemblyState() : state
        assembly?.apply(pose, build: build)
        doors?.apply(twin, five: build.five, exploded: pose.active)
        actuators?.update(twin, rear: build.wiper, exploded: pose.active)
        spill?.apply(twin, hidden: pose.active, build: build)
        cockpit?.apply(build, twin)
        steering?.apply(build)
        cluster?.apply(twin, sample: needles, lamps: lamps, instruments: build.instruments ?? .small)
        lighting?.apply(night: twin.night, inside: twin.inside)
        backdrop?.apply(night: twin.night)
        apply(build)
        fusion?.follow(whole: !pose.active)
        // From outside, screws and switch symbols are smaller than a pixel.
        lens?.categoryBitMask = Fusion.Layer.part | Fusion.Layer.fused | Fusion.Layer.light | Fusion.Layer.room | (twin.inside ? Fusion.Layer.detail : 0)
    }

    /// At once, for pictures drawn without a window.
    func mount(_ source: SCNScene, on view: SCNView, quality: StudioQuality = .standard) {
        for step in prepare(source, on: view, quality: quality) { step() }
        finish()
    }

    /// Step by step, so that the garage door keeps moving while the car is put together.
    func mountGently(_ source: SCNScene, on view: SCNView, quality: StudioQuality, then done: @escaping () -> Void) {
        let steps = prepare(source, on: view, quality: quality)
        Task {
            for step in steps {
                step()
                try? await Task.sleep(for: .milliseconds(12))
            }
            finish()
            done()
        }
    }

    private func finish() {
        mounted = true
        guard let next = waiting else { return }
        waiting = nil
        refresh(build: next.build, twin: next.twin, assembly: next.assembly, lamps: next.lamps, needles: next.needles)
    }

    private func prepare(_ source: SCNScene, on view: SCNView, quality: StudioQuality) -> [() -> Void] {
        view.antialiasingMode =
            quality == .detail ? .multisampling4X : quality == .fast ? .none : .multisampling2X
        let scene = SCNScene()
        view.scene = scene
        let pivot = SCNNode()
        pivot.name = "turntable"
        scene.rootNode.addChildNode(pivot)
        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.zNear = 0.01
        camera.camera?.zFar = 48
        scene.rootNode.addChildNode(camera)
        view.pointOfView = camera
        lens = camera.camera
        var model = SCNNode()
        // Nothing is drawn while it is half built.
        pivot.isHidden = true
        return [
            {
                model = ModelSource.instance(from: source)
                model.eulerAngles.x = -.pi / 2
                pivot.addChildNode(model)
            },
            { self.steering = WheelRig(model: model) },
            { [self] in
                let materials = CarMaterials()
                model.enumerateChildNodes { [self] node, _ in
                    // Only filter shadow casters. All components remain visible, selectable and animated.
                    if node.geometry != nil { node.castsShadow = quality.castsShadow(node) }
                    let name = node.parent?.name ?? ""
                    let tag = String(name.prefix(while: { $0 != "_" }))
                    if node.geometry != nil && (tag == "Cube" || tag == "Wiper") {
                        node.isHidden = true
                        return
                    }
                    if node.geometry != nil,
                        Configuration.groups.contains(tag) || tag == "ThreeStrip" || tag == "FiveStrip"
                    {
                        groups[tag, default: []].append(node)
                        if name.contains("_Tyre") {
                            tyres.append((node, tag, name.contains("_TyreAlt")))
                        }
                    } else if node.geometry != nil, name.hasPrefix("Cabin_Door") {
                        groups["Five", default: []].append(node)
                    }
                    materials.register(node, name: name, tag: tag)
                }
                self.materials = materials
                shell = model
            },
            { self.doors = DoorRig(model: model); self.assembly = Assembly(model: model); self.actuators = Actuators(model: model) },
            { self.cockpit = CabinRig(model: model) },
            { self.cluster = ClusterRig(model: model) },
            { self.spill = FloorLighting(pivot: pivot, quality: quality) },
            {
                self.backdrop = StudioBackdrop(scene: scene)
                self.spill?.surroundings = self.backdrop?.room.surfaces ?? []
            },
            { self.fusion = Fusion(model: model) },
            { self.lighting = GarageLighting(scene: scene, camera: camera.camera!, quality: quality); pivot.isHidden = false },
        ]
    }
}
