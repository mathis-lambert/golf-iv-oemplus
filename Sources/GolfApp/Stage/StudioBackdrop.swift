import AppKit
import SceneKit

/// The workshop around the turntable, by day and by night. It also fills the view from the cabin.
@MainActor final class StudioBackdrop {
    let room = GarageRoom()
    private weak var scene: SCNScene?
    private var isNight: Bool?

    init(scene: SCNScene) {
        self.scene = scene
        scene.rootNode.addChildNode(room.node)
        apply(night: false)
    }

    func apply(night: Bool) {
        guard isNight != night else { return }
        SCNTransaction.begin()
        SCNTransaction.animationDuration = isNight == nil ? 0 : 0.7
        isNight = night
        room.apply(night: night)
        // Only seen above the walls, from high up.
        scene?.background.contents = night ? NSColor(srgbRed: 0.03, green: 0.035, blue: 0.05, alpha: 1) : NSColor(srgbRed: 0.88, green: 0.86, blue: 0.82, alpha: 1)
        SCNTransaction.commit()
    }
}
