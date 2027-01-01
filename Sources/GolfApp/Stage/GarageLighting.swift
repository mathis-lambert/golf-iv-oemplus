import AppKit
import SceneKit

/// Camera exposure, lamps and reflections of the workshop, by day, by night and from the cabin.
/// These lights only reach the car: the room carries its own baked light.
@MainActor final class GarageLighting {
    private typealias Setting = (from: SCNVector3, power: CGFloat, color: NSColor)
    private var lights: [(node: SCNNode, light: SCNLight, day: Setting, night: Setting)] = []
    private let camera: SCNCamera
    private let quality: StudioQuality
    private weak var scene: SCNScene?
    private var ambience: (night: Bool, cabin: Bool)?
    private let reflections = [false: GarageShade.file("Studio", "hdr"), true: GarageShade.file("GarageNight", "hdr")]

    init(scene: SCNScene, camera: SCNCamera, quality: StudioQuality) {
        self.scene = scene
        self.camera = camera
        self.quality = quality
        camera.wantsHDR = true
        camera.exposureOffset = 0.1
        // Every page keeps the same light.
        camera.wantsExposureAdaptation = false
        camera.bloomThreshold = 1.02
        camera.bloomBlurRadius = 14
        let white = NSColor(srgbRed: 1, green: 0.99, blue: 0.97, alpha: 1)
        let sun = NSColor(srgbRed: 1, green: 0.86, blue: 0.68, alpha: 1)
        let dusk = NSColor(srgbRed: 0.60, green: 0.72, blue: 1, alpha: 1)
        let tungsten = NSColor(srgbRed: 1, green: 0.74, blue: 0.48, alpha: 1)
        // Ceiling, facade, wall in front of the nose. A single shadow map.
        // By night the moon outlines the roof, the lamps of the walls warm the flanks.
        let overhead = SCNVector3(3, 6, 3), front = SCNVector3(0, 2, 4)
        let settings: [(day: Setting, night: Setting)] = [
            ((overhead, 440, white), (overhead, 90, tungsten)),
            ((SCNVector3(2.7, 2.1, -4.5), 260, sun), (SCNVector3(-3, 4, -4), 170, dusk)),
            ((front, 110, white), (SCNVector3(4, 1.6, 2.4), 70, tungsten)),
        ]
        for (index, (day, night)) in settings.enumerated() {
            let node = SCNNode()
            let light = SCNLight()
            light.type = .directional
            light.intensity = day.power
            if index == 0 && quality != .fast {
                light.castsShadow = true
                light.orthographicScale = 4
                let size: CGFloat = quality == .detail ? 2048 : 1536
                light.shadowMapSize = CGSize(width: size, height: size)
                light.shadowRadius = 6
                light.shadowSampleCount = quality == .detail ? 12 : 5
                light.shadowColor = NSColor.black.withAlphaComponent(0.63)
            }
            lights.append((node, light, day, night))
            node.light = light
            scene.rootNode.addChildNode(node)
        }
    }

    func apply(night: Bool, inside: Bool) {
        guard ambience.map({ $0 != (night, inside) }) ?? true else { return }
        let turning = ambience.map { $0.night != night } ?? false
        let first = ambience == nil
        ambience = (night, inside)
        let level: CGFloat = night ? (inside ? 0.35 : 1) : inside ? 0.36 : 1
        let mirror: CGFloat = night ? (inside ? 0.6 : 1) : inside ? 0.28 : 0.5
        SCNTransaction.begin()
        SCNTransaction.animationDuration = first ? 0 : 0.7
        camera.bloomIntensity = quality == .fast || inside ? 0 : night ? 0.55 : 0.12
        camera.vignettingIntensity = quality == .fast || inside ? 0 : night ? 0.55 : 0.22
        camera.vignettingPower = 0.9
        for entry in lights {
            let now = night ? entry.night : entry.day
            entry.light.intensity = now.power * level
            entry.light.color = now.color
            entry.node.position = now.from
            entry.node.look(at: SCNVector3Zero)
        }
        SCNTransaction.commit()
        // Reflections cannot be mixed: they dip, change, then rise again.
        guard let mirrorSlot = scene?.lightingEnvironment else { return }
        guard turning else {
            if first { mirrorSlot.contents = reflections[night] ?? nil }
            SCNTransaction.begin()
            SCNTransaction.animationDuration = first ? 0 : 0.7
            mirrorSlot.intensity = mirror
            SCNTransaction.commit()
            return
        }
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.28
        SCNTransaction.completionBlock = { [weak self] in
            Task { @MainActor in
                guard let self, self.ambience?.night == night else { return }
                mirrorSlot.contents = self.reflections[night] ?? nil
                SCNTransaction.begin()
                SCNTransaction.animationDuration = 0.42
                mirrorSlot.intensity = mirror
                SCNTransaction.commit()
            }
        }
        mirrorSlot.intensity = 0.05
        SCNTransaction.commit()
    }
}
