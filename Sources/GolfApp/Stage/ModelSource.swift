import GolfCore
import SceneKit
import SwiftUI

/// The read-only template is loaded once. Each viewport owns its materials and its animations.
@MainActor final class ModelSource {
    static let shared = ModelSource()
    // Immutable handoff from the loader. No scene mutations outside the main actor.
    private struct Template: @unchecked Sendable { let scene: SCNScene }
    private var loading: Task<Template, Error>?
    private(set) var importing = false

    func waitForImport() async {
        if let loading { _ = await loading.result }
    }

    func load() async throws -> SCNScene {
        if let loading { return try await loading.value.scene }
        WheelRig.prepare()
        let task = Task.detached(priority: .userInitiated) {
            guard let url = Bundle.module.url(forResource: "Golf", withExtension: "scn") else {
                throw CocoaError(.fileNoSuchFile)
            }
            // The dials are drawn while the model is read.
            async let art = ClusterArt.shared
            let template = try Template(scene: SCNScene(url: url))
            _ = await art
            return template
        }
        loading = task
        importing = true
        defer { importing = false }
        do { return try await task.value.scene } catch {
            loading = nil
            throw error
        }
    }

    static func instance(from scene: SCNScene) -> SCNNode {
        let model = scene.rootNode.clone()
        var materials = [ObjectIdentifier: SCNMaterial]()
        model.enumerateChildNodes { node, _ in
            guard let geometry = node.geometry?.copy() as? SCNGeometry else { return }
            geometry.materials = geometry.materials.map { source in
                let key = ObjectIdentifier(source)
                if let copy = materials[key] { return copy }
                let copy = source.copy() as! SCNMaterial
                materials[key] = copy
                return copy
            }
            node.geometry = geometry
        }
        return model
    }
}
