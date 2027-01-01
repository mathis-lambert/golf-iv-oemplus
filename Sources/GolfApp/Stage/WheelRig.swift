import AppKit
import GolfCore
import SceneKit

/// The two factory steering wheels, three and four spokes. Replaces the wheels of the car model.
@MainActor final class WheelRig {
    private var wheels = [Int: [SCNNode]]()

    /// Loaded once. Each viewport copies the nodes and the materials, not the vertices.
    private nonisolated static let template = Template(parts: {
        guard let url = Bundle.module.url(forResource: "SteeringWheel", withExtension: "usdz"), let scene = try? SCNScene(url: url) else { return [] }
        var materials = [String: SCNMaterial](), parts = [SCNNode]()
        scene.rootNode.enumerateChildNodes { mesh, _ in
            guard let part = mesh.parent, part.name?.hasPrefix("Cabin_Wheel") == true, let source = mesh.geometry,
                let original = source.firstMaterial, let geometry = welded(source)
            else { return }
            let id = original.name ?? ""
            if materials[id] == nil { materials[id] = finish(original) }
            geometry.firstMaterial = materials[id]
            let copy = SCNNode()
            copy.name = part.name
            copy.simdTransform = part.simdWorldTransform
            let child = SCNNode(geometry: geometry)
            child.name = mesh.name
            copy.addChildNode(child)
            parts.append(copy)
        }
        return parts
    }())
    // Written once by the first reader, only copied afterwards.
    private struct Template: @unchecked Sendable { let parts: [SCNNode] }

    /// Reads the file away from the main actor while the car loads.
    nonisolated static func prepare() { Task.detached(priority: .userInitiated) { _ = template } }

    init(model: SCNNode) {
        guard !Self.template.parts.isEmpty else { return }
        var old = [SCNNode]()
        model.enumerateChildNodes { node, _ in
            if node.name?.hasPrefix("Cabin_Wheel") == true { old.append(node) }
        }
        let mount = old.first?.parent ?? model
        for node in old { node.removeFromParentNode() }

        var materials = [ObjectIdentifier: SCNMaterial]()
        for source in Self.template.parts {
            let part = source.clone()
            for mesh in part.childNodes {
                guard let geometry = mesh.geometry?.copy() as? SCNGeometry, let original = geometry.firstMaterial else { continue }
                let material = materials[ObjectIdentifier(original)] ?? original.copy() as! SCNMaterial
                materials[ObjectIdentifier(original)] = material
                geometry.firstMaterial = material
                mesh.geometry = geometry
            }
            mount.addChildNode(part)
            wheels[part.name!.hasPrefix("Cabin_Wheel4") ? 1 : 0, default: []].append(part)
        }
    }

    func apply(_ config: Configuration) {
        let choice = config.wheel == 1 ? 1 : 0
        for (key, nodes) in wheels {
            for node in nodes where node.isHidden != (key != choice) { node.isHidden = key != choice }
        }
    }

    /// The second UV channel holds the baked sky visibility, 0.5 in the open and more for raised lettering.
    private nonisolated static func shade(_ gain: Double) -> NSImage {
        let image = NSImage(size: NSSize(width: 256, height: 4))
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 256, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 1024, bitsPerPixel: 32)!
        for y in 0..<4 {
            for x in 0..<256 {
                let grey = UInt8(255 * min(1, gain * (0.06 + pow(Double(x) / 127.5, 1.15))))
                for channel in 0..<3 { bitmap.bitmapData![y * 1024 + x * 4 + channel] = grey }
                bitmap.bitmapData![y * 1024 + x * 4 + 3] = 255
            }
        }
        image.addRepresentation(bitmap)
        return image
    }

    /// The importer keeps one index per attribute and leaves out the tangents. Weld both into plain triangles.
    private nonisolated static func welded(_ source: SCNGeometry) -> SCNGeometry? {
        let sources = source.sources, channels = source.geometrySourceChannels?.map(\.intValue) ?? sources.map { _ in 0 }
        guard let element = source.elements.first, element.primitiveType == .polygon, element.bytesPerIndex == 4,
            let place = sources.firstIndex(where: { $0.semantic == .vertex }), let facing = sources.firstIndex(where: { $0.semantic == .normal })
        else { return nil }
        // Two UV sets, in any order. The baked shade is the one with a constant second coordinate.
        let maps = sources.indices.filter { sources[$0].semantic == .texcoord }.map { (index: $0, values: vectors(sources[$0])) }
        func isShade(_ map: [SIMD3<Float>]) -> Bool { map.allSatisfy { abs($0.y - 0.5) < 0.001 } }
        guard let grain = maps.first(where: { !isShade($0.values) }), let shade = maps.first(where: { isShade($0.values) }) else { return nil }
        let allPoints = vectors(sources[place]), allNormals = vectors(sources[facing])

        var points = [SIMD3<Float>](), normals = points, map = [SIMD2<Float>](), light = map, triangles = [UInt32]()
        var known = [UInt64: UInt32](minimumCapacity: allPoints.count * 2)
        let width = max(1, element.indicesChannelCount)
        element.data.withUnsafeBytes { bytes in
            let data = bytes.bindMemory(to: UInt32.self)
            var cursor = element.primitiveCount
            for face in 0..<element.primitiveCount {
                let count = Int(data[face])
                var corner = [UInt32]()
                for _ in 0..<count {
                    func index(_ source: Int) -> Int { Int(data[cursor + channels[source]]) }
                    let point = index(place), uv = index(grain.index), key = UInt64(point) << 32 | UInt64(uv)
                    if let old = known[key] {
                        corner.append(old)
                    } else {
                        known[key] = UInt32(points.count)
                        corner.append(UInt32(points.count))
                        points.append(allPoints[point])
                        normals.append(allNormals[index(facing)])
                        map.append(SIMD2(grain.values[uv].x, grain.values[uv].y))
                        light.append(SIMD2(shade.values[index(shade.index)].x, 0.5))
                    }
                    cursor += width
                }
                for k in 1..<max(2, count - 1) { triangles += [corner[0], corner[k], corner[k + 1]] }
            }
        }

        var along = [SIMD3<Float>](repeating: .zero, count: points.count), across = along
        for t in stride(from: 0, to: triangles.count, by: 3) {
            let a = Int(triangles[t]), b = Int(triangles[t + 1]), c = Int(triangles[t + 2])
            let e = points[b] - points[a], f = points[c] - points[a]
            let u = map[b] - map[a], v = map[c] - map[a]
            let side: Float = u.x * v.y - v.x * u.y < 0 ? -1 : 1
            for i in [a, b, c] {
                along[i] += (e * v.y - f * u.y) * side
                across[i] += (f * u.x - e * v.x) * side
            }
        }
        let tangents = points.indices.map { i -> SIMD4<Float> in
            let n = normals[i], flat = along[i] - n * simd_dot(n, along[i])
            let t = simd_length(flat) > 0 ? simd_normalize(flat) : SIMD3(1, 0, 0)
            return SIMD4(t, simd_dot(simd_cross(n, t), across[i]) < 0 ? -1 : 1)
        }
        func packed<T>(_ values: [T], _ semantic: SCNGeometrySource.Semantic, _ components: Int) -> SCNGeometrySource {
            SCNGeometrySource(
                data: values.withUnsafeBytes { Data($0) }, semantic: semantic, vectorCount: values.count, usesFloatComponents: true,
                componentsPerVector: components, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<T>.stride)
        }
        let result = SCNGeometry(
            sources: [
                packed(points, .vertex, 3), packed(normals, .normal, 3), packed(tangents, .tangent, 4),
                packed(map, .texcoord, 2), packed(light, .texcoord, 2),
            ], elements: [SCNGeometryElement(indices: triangles, primitiveType: .triangles)])
        result.name = source.name
        return result
    }

    private nonisolated static func vectors(_ source: SCNGeometrySource) -> [SIMD3<Float>] {
        source.data.withUnsafeBytes { bytes in
            (0..<source.vectorCount).map { i in
                var out = SIMD3<Float>()
                for k in 0..<min(3, source.componentsPerVector) {
                    out[k] = bytes.loadUnaligned(fromByteOffset: source.dataOffset + i * source.dataStride + k * 4, as: Float.self)
                }
                return out
            }
        }
    }

    private nonisolated static func finish(_ material: SCNMaterial) -> SCNMaterial {
        material.lightingModel = .physicallyBased
        for property in [material.diffuse, material.normal, material.roughness] where !(property.contents is NSColor) {
            property.mappingChannel = 0
            property.wrapS = .repeat
            property.wrapT = .repeat
            property.mipFilter = .linear
            property.maxAnisotropy = 8
        }
        for property in [material.ambientOcclusion, material.multiply] {
            property.contents = shade(1)
            property.mappingChannel = 1
            property.wrapS = .clamp
            property.wrapT = .clamp
        }
        switch material.name {
        case "WheelChrome": material.multiply.intensity = 0
        case "WheelBlack": material.multiply.contents = shade(0.4)
        case "WheelPad": material.multiply.contents = shade(0.72)
        default: material.multiply.contents = shade(0.62)
        }
        return material
    }
}
