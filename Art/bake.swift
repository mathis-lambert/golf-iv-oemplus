import SceneKit

/// Prepares a model for the screen: triangles only, one index per corner, repeated meshes stored once.
/// Usage: swift -O Art/bake.swift Art/Golf.usdz Sources/GolfApp/Resources/Golf.scn
struct Corner: Hashable { let values: [UInt32] }

func cut(_ corners: [SIMD3<Float>]) -> [(Int, Int, Int)] {
    var normal = SIMD3<Float>()
    for index in corners.indices { normal += simd_cross(corners[index] - corners[0], corners[(index + 1) % corners.count] - corners[0]) }
    func turn(_ a: Int, _ b: Int, _ c: Int) -> Float { simd_dot(simd_cross(corners[b] - corners[a], corners[c] - corners[a]), normal) }
    // Same diagonals as SceneKit, so that shading stays as drawn in Blender.
    let count = corners.count
    if corners.indices.allSatisfy({ turn($0, ($0 + 1) % count, ($0 + 2) % count) >= 0 }) { return (1..<count - 1).map { (0, $0, $0 + 1) } }
    var left = Array(corners.indices), out = [(Int, Int, Int)]()
    while left.count > 3 {
        // Ear clipping: faces may be hollow.
        let ear = left.indices.first { place in
            let a = left[(place + left.count - 1) % left.count], b = left[place], c = left[(place + 1) % left.count]
            guard turn(a, b, c) > 0 else { return false }
            return !left.contains { $0 != a && $0 != b && $0 != c && turn(a, b, $0) >= 0 && turn(b, c, $0) >= 0 && turn(c, a, $0) >= 0 }
        } ?? 0
        out.append((left[(ear + left.count - 1) % left.count], left[ear], left[(ear + 1) % left.count]))
        left.remove(at: ear)
    }
    out.append((left[0], left[1], left[2]))
    return out
}

func words(_ element: SCNGeometryElement) -> [UInt32] {
    let size = element.bytesPerIndex
    return element.data.withUnsafeBytes { bytes in
        (0..<bytes.count / size).map {
            size == 4 ? bytes.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self) : size == 2 ? UInt32(bytes.loadUnaligned(fromByteOffset: $0 * 2, as: UInt16.self)) : UInt32(bytes[$0])
        }
    }
}

/// Normals shared by the faces around each point, for meshes that come without any.
func smooth(_ shape: SCNGeometry, channel: Int) -> SCNGeometrySource {
    let source = shape.sources(for: .vertex)[0]
    let points = source.data.withUnsafeBytes { raw in
        (0..<source.vectorCount).map { item in
            let start = source.dataOffset + item * source.dataStride
            return SIMD3(raw.loadUnaligned(fromByteOffset: start, as: Float.self), raw.loadUnaligned(fromByteOffset: start + 4, as: Float.self), raw.loadUnaligned(fromByteOffset: start + 8, as: Float.self))
        }
    }
    var sums = [SIMD3<Float>](repeating: .zero, count: points.count)
    for element in shape.elements {
        let numbers = words(element), polygon = element.primitiveType == .polygon, faces = element.primitiveCount, wide = max(1, element.indicesChannelCount)
        let start = polygon ? faces : 0
        let total = polygon ? numbers[0..<faces].reduce(0) { $0 + Int($1) } : faces * 3
        var next = 0
        for face in 0..<faces {
            let sides = polygon ? Int(numbers[face]) : 3
            let ring = (0..<sides).map { Int(numbers[element.hasInterleavedIndicesChannels ? start + (next + $0) * wide + channel : start + channel * total + next + $0]) }
            next += sides
            var normal = SIMD3<Float>.zero
            for side in 0..<sides { normal += simd_cross(points[ring[side]], points[ring[(side + 1) % sides]]) }
            for point in ring { sums[point] += normal }
        }
    }
    return SCNGeometrySource(normals: sums.map { SCNVector3(simd_length($0) > 0 ? simd_normalize($0) : $0) })
}

/// Evens out the reflections of painted panels: each normal follows its neighbours within `reach`,
/// except across a real edge. Points do not move.
func polish(points: [Float], normals: [Float], triangles: [[UInt32]], reach: Float = 0.05, rounds: Int = 3, agree: Float = 0.9) -> [Float] {
    let count = points.count / 3
    func at(_ list: [Float], _ i: Int) -> SIMD3<Float> { SIMD3(list[i * 3], list[i * 3 + 1], list[i * 3 + 2]) }
    let places = (0..<count).map { at(points, $0) }
    var now = (0..<count).map { at(normals, $0) }, area = [Float](repeating: 0, count: count)
    for list in triangles {
        for start in stride(from: 0, to: list.count, by: 3) {
            let a = Int(list[start]), b = Int(list[start + 1]), c = Int(list[start + 2])
            let size = simd_length(simd_cross(places[b] - places[a], places[c] - places[a]))
            area[a] += size; area[b] += size; area[c] += size
        }
    }
    func cell(_ p: SIMD3<Float>) -> SIMD3<Int32> { SIMD3<Int32>((p / reach).rounded(.down)) }
    var grid = [SIMD3<Int32>: [Int]]()
    for index in 0..<count { grid[cell(places[index]), default: []].append(index) }
    let near = (0..<count).map { index -> [(Int, Float)] in
        let home = cell(places[index])
        var found = [(Int, Float)]()
        for x in -1...1 { for y in -1...1 { for z in -1...1 {
            for other in grid[home &+ SIMD3<Int32>(Int32(x), Int32(y), Int32(z))] ?? [] {
                let far = simd_distance_squared(places[index], places[other]) / (reach * reach)
                if far < 1 { found.append((other, area[other] * (1 - far) * (1 - far))) }
            }
        } } }
        return found
    }
    for _ in 0..<rounds {
        now = (0..<count).map { index in
            let mine = now[index]
            var sum = mine * 1e-9
            for (other, weight) in near[index] {
                let same = simd_dot(mine, now[other])
                if same > agree { sum += now[other] * weight * (same - agree) / (1 - agree) }
            }
            return simd_normalize(sum)
        }
    }
    return now.flatMap { [$0.x, $0.y, $0.z] }
}

func bake(_ shape: SCNGeometry, name: String) -> SCNGeometry {
    var sources = shape.sources
    var channels = shape.geometrySourceChannels?.map(\.intValue) ?? Array(repeating: 0, count: sources.count)
    if shape.sources(for: .normal).isEmpty {
        sources.append(smooth(shape, channel: channels[sources.firstIndex { $0.semantic == .vertex }!]))
        channels.append(channels[sources.firstIndex { $0.semantic == .vertex }!])
    }
    let vectors = sources.map { source in
        source.data.withUnsafeBytes { raw in
            (0..<source.vectorCount).map { item in
                (0..<source.componentsPerVector).map { part -> Float in
                    let start = source.dataOffset + item * source.dataStride + part * source.bytesPerComponent
                    return source.bytesPerComponent == 8 ? Float(raw.loadUnaligned(fromByteOffset: start, as: Double.self)) : raw.loadUnaligned(fromByteOffset: start, as: Float.self)
                }
            }
        }
    }
    let place = sources.firstIndex { $0.semantic == .vertex }!
    var known = [Corner: UInt32](), out = [[Float]](repeating: [], count: sources.count)
    var cuts = [[UInt32]]()
    let elements = shape.elements.map { element -> SCNGeometryElement in
        let wide = max(1, element.indicesChannelCount), numbers = words(element)
        let polygon = element.primitiveType == .polygon
        precondition(polygon || element.primitiveType == .triangles)
        let faces = element.primitiveCount, start = polygon ? faces : 0
        let total = polygon ? numbers[0..<faces].reduce(0) { $0 + Int($1) } : faces * 3
        func index(_ corner: Int, _ channel: Int) -> Int {
            Int(numbers[element.hasInterleavedIndicesChannels ? start + corner * wide + channel : start + channel * total + corner])
        }
        func vertex(_ corner: Int) -> UInt32 {
            let values = sources.indices.map { vectors[$0][index(corner, wide == 1 ? 0 : channels[$0])] }
            // Welded on their exact value.
            let key = Corner(values: values.flatMap { $0.map(\.bitPattern) })
            if let same = known[key] { return same }
            let number = UInt32(known.count)
            known[key] = number
            for slot in out.indices { out[slot] += values[slot] }
            return number
        }
        var indices = [UInt32](), next = 0
        for face in 0..<faces {
            let sides = polygon ? Int(numbers[face]) : 3
            defer { next += sides }
            guard sides >= 3 else { continue }
            let ring = (0..<sides).map { vertex(next + $0) }
            let points = ring.map { corner -> SIMD3<Float> in
                let first = Int(corner) * 3
                return SIMD3<Float>(out[place][first], out[place][first + 1], out[place][first + 2])
            }
            for (a, b, c) in sides == 3 ? [(0, 1, 2)] : cut(points) where ring[a] != ring[b] && ring[b] != ring[c] && ring[a] != ring[c] {
                indices += [ring[a], ring[b], ring[c]]
            }
        }
        cuts.append(indices)
        return SCNGeometryElement(indices: indices, primitiveType: .triangles)
    }
    // Tight rolls over the rear bumper and under the rear window.
    let soft = ["Street_Rear", "Sport_BumperBack", "Tailgate_OuterSkin"].contains { name.hasPrefix($0) }
    if known.count > (soft ? 500 : 4000), shape.materials.first?.name == "Paint2", let side = sources.firstIndex(where: { $0.semantic == .normal }) {
        out[side] = polish(points: out[place], normals: out[side], triangles: cuts, agree: soft ? 0.6 : 0.9)
    }
    let made = zip(sources, out).map { source, values in
        SCNGeometrySource(
            data: values.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: source.semantic, vectorCount: known.count, usesFloatComponents: true,
            componentsPerVector: source.componentsPerVector, bytesPerComponent: 4, dataOffset: 0, dataStride: source.componentsPerVector * 4)
    }
    let result = SCNGeometry(sources: made, elements: elements)
    result.name = shape.name
    result.materials = shape.materials
    return result
}

let scene = try SCNScene(url: URL(fileURLWithPath: CommandLine.arguments[1]))
var nodes = [SCNNode]()
scene.rootNode.enumerateHierarchy { node, _ in if node.geometry != nil { nodes.append(node) } }
nonisolated(unsafe) var baked = [SCNGeometry?](repeating: nil, count: nodes.count)
let shapes = nodes.map { $0.geometry! }
nonisolated(unsafe) let input = shapes
let names = nodes.map { $0.parent?.name ?? "" }
let lock = NSLock()
DispatchQueue.concurrentPerform(iterations: shapes.count) { index in
    let empty = input[index].elements.isEmpty || input[index].sources.isEmpty
    let result = empty ? nil : bake(input[index], name: names[index])
    lock.withLock { baked[index] = result }
}
var triangles = 0
for (node, shape) in zip(nodes, baked) { node.geometry = shape; triangles += shape?.elements.reduce(0) { $0 + $1.primitiveCount } ?? 0 }

/// The underbody stops short of the rear wings: a liner closes the wheel arch up to the bumper.
/// Metres, z up, y towards the rear. Drawn from both sides.
func liner(side: Float) -> SCNGeometry {
    let steps = 28, axle = SIMD2<Float>(1.297, 0.312)
    var points = [SCNVector3](), normals = [SCNVector3](), indices = [UInt32]()
    for facing in [Float(-1), 1] {
        let base = UInt32(points.count)
        for step in 0...steps {
            let degrees = -9 + 79 * Float(step) / Float(steps)
            // Follows the bumper, then tucks under the wing.
            let high = max(0, degrees - 32) / 38, low = max(0, 4 - degrees) / 13
            let turn = degrees * .pi / 180, radius = 0.347 + 0.034 * high
            let way = SIMD2<Float>(cos(turn), sin(turn)), spot = axle + way * radius
            for x in [Float(0.6), 0.846 - 0.025 * high - 0.045 * low] {
                points.append(SCNVector3(side * x, spot.x, spot.y))
                normals.append(SCNVector3(0, facing * way.x, facing * way.y))
            }
        }
        for step in 0..<UInt32(steps) {
            let a = base + step * 2, b = a + 1, c = a + 2, d = a + 3
            indices += facing * side > 0 ? [a, b, c, c, b, d] : [a, c, b, c, d, b]
        }
    }
    return SCNGeometry(sources: [SCNGeometrySource(vertices: points), SCNGeometrySource(normals: normals)], elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
}
guard let floor = nodes.first(where: { $0.parent?.name?.hasPrefix("Underbody_") == true }), let frame = floor.parent else { fatalError("No underbody") }
let black = shapes.lazy.flatMap(\.materials).first { $0.name == "ApertureEPDM" }!
for side in [Float(1), -1] {
    let node = SCNNode(geometry: liner(side: side))
    node.name = side > 0 ? "LinerL" : "LinerR"
    node.geometry?.materials = [black]
    node.simdTransform = frame.simdWorldTransform.inverse
    frame.addChildNode(node)
}
let ok = scene.write(to: URL(fileURLWithPath: CommandLine.arguments[2]), options: nil, delegate: nil, progressHandler: nil)
print(ok ? "Baked" : "FAILED", nodes.count, "meshes,", triangles, "triangles")
exit(ok ? 0 : 1)
