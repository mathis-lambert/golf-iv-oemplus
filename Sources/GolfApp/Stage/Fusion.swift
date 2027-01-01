import SceneKit

/// Draws the car with a few large meshes instead of a thousand small ones.
/// The original parts stay in the scene, for the pointer, the rigs and the exploded view. As soon as one of them
/// moves or appears, its mesh is set aside and the original is drawn until the next fusion.
@MainActor final class Fusion {
    /// Drawn as is, kept for the pointer only, result of a fusion, fused and too small to be seen from outside.
    enum Layer { static let part = 1, spare = 2, fused = 4, detail = 8, light = 16, room = 32 }
    static let pointer = Layer.part | Layer.spare

    private struct Member {
        let node: SCNNode
        let anchor: SCNNode
        let moving: Bool
        let shape: SCNGeometry
        let layout: [String]
        /// Asking SceneKit for a size later would wait for the picture being drawn.
        let tiny: Bool
        var moves = 0
        var place = simd_float4x4()
    }
    private struct Block {
        let node: SCNNode
        let members: [Int]
    }
    private let model: SCNNode
    private var members = [Member]()
    private var blocks = [Block]()
    private var job: Task<Void, Never>?
    private var generation = 0
    private var again = false
    private(set) var ready = false

    init(model: SCNNode) {
        self.model = model
        model.enumerateChildNodes { [self] node, _ in
            guard let shape = node.geometry, !shape.sources(for: .vertex).isEmpty else { return }
            var anchor = model
            var moving = Self.clear(shape) || node.name?.hasPrefix("Display.") == true || shape.elements.contains { $0.primitiveType != .triangles }
            var step: SCNNode? = node
            while let item = step, item !== model {
                let name = item.name ?? ""
                if name.hasPrefix("hinge.") { anchor = item; break }
                if name.hasPrefix("Wiper") || name == ClusterNeedle.name || name.contains("LockPin") || name.contains("Regulator") { moving = true }
                step = item.parent
            }
            let tiny = node.parent?.name?.hasPrefix("Cabin_") == true && !node.castsShadow && shape.boundingSphere.radius < 0.045
            members.append(Member(node: node, anchor: anchor, moving: moving, shape: shape, layout: shape.sources.map(\.semantic.rawValue).sorted(), tiny: tiny))
        }
    }

    private static func clear(_ shape: SCNGeometry) -> Bool {
        shape.materials.contains { $0.transparency < 1 || $0.blendMode != .alpha || !$0.writesToDepthBuffer || $0.shaderModifiers?.values.contains { $0.contains("#pragma transparent") || $0.contains(MaterialShaders.alone) } == true }
    }
    private func seen(_ node: SCNNode) -> Bool {
        var step: SCNNode? = node
        while let item = step, item !== model { if item.isHidden || item.opacity < 0.99 { return false }; step = item.parent }
        return true
    }

    /// Call after the rigs. `whole` is false in the exploded view.
    func follow(whole: Bool) {
        guard whole else {
            job?.cancel()
            job = nil
            again = false
            generation += 1
            release(blocks)
            blocks = []
            ready = false
            return
        }
        var broken = [Block](), kept = [Block]()
        for block in blocks {
            var good = true
            for index in block.members {
                let member = members[index]
                if member.node.simdConvertTransform(matrix_identity_float4x4, to: member.anchor) != member.place { members[index].moves += 1; good = false }
                else if !seen(member.node) { good = false }
                else if let shape = member.node.geometry, let ours = block.node.geometry?.materials, !zip(shape.materials, ours).allSatisfy(Key.same) { good = false }
            }
            if good { kept.append(block) } else { broken.append(block) }
        }
        release(broken)
        blocks = kept
        let loose = members.contains { $0.node.categoryBitMask == Layer.part && fit($0) && seen($0.node) }
        if !broken.isEmpty || loose { plan() }
    }

    private func fit(_ member: Member) -> Bool { !member.moving && member.moves < 3 }
    private func release(_ gone: [Block]) {
        for block in gone {
            for index in block.members { members[index].node.categoryBitMask = Layer.part }
            block.node.removeFromParentNode()
        }
    }

    /// Waits for the hand to stop, then works away from the main thread.
    private func plan() {
        // A round already under way ends first, then looks again.
        if job != nil { again = true; return }
        generation += 1
        let round = generation
        job = Task {
            try? await Task.sleep(for: .seconds(ready ? 0.6 : 0.05))
            guard !Task.isCancelled else { return }
            again = false
            var groups = [Key: [Int]]()
            for index in members.indices where members[index].node.categoryBitMask == Layer.part && fit(members[index]) && seen(members[index].node) {
                let node = members[index].node
                members[index].place = node.simdConvertTransform(matrix_identity_float4x4, to: members[index].anchor)
                groups[Key(members[index]), default: []].append(index)
            }
            for (key, list) in groups where list.count > 1 {
                let pieces = list.map { Piece(members[$0].node.geometry!, members[$0].place) }
                let merged = await Task.detached(priority: .userInitiated) { Piece.join(pieces) }.value
                guard !Task.isCancelled, round == generation else { return }
                // Something may have moved meanwhile.
                guard let merged, list.allSatisfy({ index in
                    let member = members[index]
                    return seen(member.node) && member.node.simdConvertTransform(matrix_identity_float4x4, to: member.anchor) == member.place
                }) else { continue }
                merged.shape.materials = key.materials
                let node = SCNNode(geometry: merged.shape)
                node.name = "fused"
                node.categoryBitMask = key.detail ? Layer.detail : Layer.fused
                node.castsShadow = key.shadow
                node.renderingOrder = key.order
                members[list[0]].anchor.addChildNode(node)
                for index in list { members[index].node.categoryBitMask = Layer.spare }
                blocks.append(Block(node: node, members: list))
            }
            ready = true
            job = nil
            if again { plan() }
        }
    }

    private struct Key: Hashable {
        let anchor: ObjectIdentifier
        let materials: [SCNMaterial]
        let shadow: Bool
        let order: Int
        let layout: [String]
        let detail: Bool
        init(_ member: Member) {
            anchor = ObjectIdentifier(member.anchor)
            materials = member.shape.materials
            shadow = member.node.castsShadow
            order = member.node.renderingOrder
            layout = member.layout
            detail = member.tiny
        }
        /// The file gives each mesh its own copy of the same few materials.
        static func same(_ a: SCNMaterial, _ b: SCNMaterial) -> Bool {
            func match(_ x: Any?, _ y: Any?) -> Bool {
                switch (x, y) {
                case (nil, nil): true
                case let (x?, y?): (x as AnyObject) === (y as AnyObject) || (x as AnyObject).isEqual(y)
                default: false
                }
            }
            if a === b { return true }
            guard a.name == b.name, a.lightingModel == b.lightingModel, a.isDoubleSided == b.isDoubleSided, a.transparency == b.transparency,
                a.cullMode == b.cullMode, a.shaderModifiers == b.shaderModifiers, a.animationKeys == b.animationKeys else { return false }
            let slots: [KeyPath<SCNMaterial, SCNMaterialProperty>] = [
                \.diffuse, \.emission, \.metalness, \.roughness, \.normal, \.clearCoat, \.clearCoatRoughness, \.specular, \.multiply, \.transparent, \.ambientOcclusion,
            ]
            return slots.allSatisfy { slot in
                let x = a[keyPath: slot], y = b[keyPath: slot]
                return x.intensity == y.intensity && x.animationKeys == y.animationKeys && match(x.contents, y.contents)
            }
        }
        static func == (a: Key, b: Key) -> Bool {
            a.anchor == b.anchor && a.shadow == b.shadow && a.order == b.order && a.layout == b.layout && a.detail == b.detail
                && a.materials.count == b.materials.count && zip(a.materials, b.materials).allSatisfy(same)
        }
        func hash(into hasher: inout Hasher) {
            hasher.combine(anchor)
            for material in materials { hasher.combine(material.name) }
            hasher.combine(shadow)
        }
    }

    /// Geometry read away from the main thread. Sources and elements never change once loaded.
    private struct Piece: @unchecked Sendable {
        struct Result: @unchecked Sendable { let shape: SCNGeometry }
        let shape: SCNGeometry
        let place: simd_float4x4
        init(_ shape: SCNGeometry, _ place: simd_float4x4) { self.shape = shape; self.place = place }

        static func join(_ pieces: [Piece]) -> Result? {
            guard let first = pieces.first else { return nil }
            let kinds = first.shape.sources.map(\.semantic)
            guard Set(kinds.map(\.rawValue)).count == kinds.count else { return nil }
            var values = [SCNGeometrySource.Semantic: [Float]]()
            var parts = kinds.reduce(into: [SCNGeometrySource.Semantic: Int]()) { $0[$1] = 0 }
            for source in first.shape.sources { parts[source.semantic] = source.componentsPerVector }
            var indices = [[UInt32]](repeating: [], count: first.shape.elementCount)
            var base = 0
            for piece in pieces {
                guard piece.shape.elementCount == indices.count, let count = piece.shape.sources(for: .vertex).first?.vectorCount else { return nil }
                let turn = simd_float3x3(
                    simd_make_float3(piece.place.columns.0), simd_make_float3(piece.place.columns.1), simd_make_float3(piece.place.columns.2))
                let straight = turn.inverse.transpose
                for source in piece.shape.sources {
                    guard source.vectorCount == count, source.usesFloatComponents, source.bytesPerComponent == 4, source.componentsPerVector == parts[source.semantic] else { return nil }
                    let width = source.componentsPerVector
                    var out = values[source.semantic] ?? []
                    out.reserveCapacity(out.count + count * width)
                    source.data.withUnsafeBytes { raw in
                        for item in 0..<count {
                            let start = source.dataOffset + item * source.dataStride
                            func read(_ part: Int) -> Float { raw.loadUnaligned(fromByteOffset: start + part * 4, as: Float.self) }
                            switch source.semantic {
                            case .vertex:
                                let point = piece.place * SIMD4(read(0), read(1), read(2), 1)
                                out.append(point.x); out.append(point.y); out.append(point.z)
                                for part in 3..<max(3, width) { out.append(read(part)) }
                            case .normal, .tangent:
                                let sense = (source.semantic == .normal ? straight : turn) * SIMD3(read(0), read(1), read(2))
                                let size = simd_length(sense)
                                let unit = size > 0 ? sense / size : sense
                                out.append(unit.x); out.append(unit.y); out.append(unit.z)
                                for part in 3..<max(3, width) { out.append(read(part)) }
                            default:
                                for part in 0..<width { out.append(read(part)) }
                            }
                        }
                    }
                    values[source.semantic] = out
                }
                let mirrored = turn.determinant < 0
                for (slot, element) in piece.shape.elements.enumerated() {
                    let size = element.bytesPerIndex
                    element.data.withUnsafeBytes { raw in
                        func read(_ item: Int) -> UInt32 {
                            switch size {
                            case 1: UInt32(raw.loadUnaligned(fromByteOffset: item, as: UInt8.self))
                            case 2: UInt32(raw.loadUnaligned(fromByteOffset: item * 2, as: UInt16.self))
                            default: raw.loadUnaligned(fromByteOffset: item * 4, as: UInt32.self)
                            }
                        }
                        func add(_ a: UInt32, _ b: UInt32, _ c: UInt32) {
                            indices[slot].append(a + UInt32(base))
                            indices[slot].append((mirrored ? c : b) + UInt32(base))
                            indices[slot].append((mirrored ? b : c) + UInt32(base))
                        }
                        for triangle in 0..<element.primitiveCount { add(read(triangle * 3), read(triangle * 3 + 1), read(triangle * 3 + 2)) }
                    }
                }
                base += count
            }
            let sources = kinds.map { kind in
                let width = parts[kind]!
                return SCNGeometrySource(
                    data: values[kind]!.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: kind, vectorCount: base,
                    usesFloatComponents: true, componentsPerVector: width, bytesPerComponent: 4, dataOffset: 0, dataStride: width * 4)
            }
            guard indices.allSatisfy({ !$0.isEmpty }) else { return nil }
            let elements = indices.map { SCNGeometryElement(indices: $0, primitiveType: .triangles) }
            return Result(shape: SCNGeometry(sources: sources, elements: elements))
        }
    }
}
