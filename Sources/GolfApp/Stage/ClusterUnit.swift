import AppKit
import GolfCore
import SceneKit

/// The instrument cluster in millimetres: x to the right of the driver, y up, z towards the driver.
/// The front plate sits at z = 0, the dials 5 mm behind it.
@MainActor final class ClusterUnit {
    let panel: SCNNode
    private(set) var needles = [String: ClusterNeedle]()
    /// Inks and halos follow the emission of these faces.
    private var printed = [SCNMaterial](), crystals = [SCNMaterial]()
    private let plate: SCNMaterial, lens: SCNMaterial
    private let satin = ClusterUnit.metal(0.20, roughness: 0.38)
    private let gloss = ClusterUnit.surface(0.003, roughness: 0.28, open: 0.45), black = ClusterUnit.surface(0.016, roughness: 0.37, open: 0.45)
    private let smoke = ClusterUnit.surface(0.003, roughness: 0.3, open: 0.26)
    /// Everything that never moves, merged into one mesh per material.
    private let fixed = SCNNode()
    private var screen: SCNNode?
    let clock: SCNMaterial, odometer: SCNMaterial, matrix: SCNMaterial
    nonisolated static let dials = 85.0, dialY = -4.2, hubs = 21.3, hubY = 30.6
    nonisolated static let floor = -5.0

    /// `body` and `cover` are parents already moved by the exploded view.
    init(body: SCNNode, cover: SCNNode, model: SCNNode) {
        func unit(_ name: String, in parent: SCNNode) -> SCNNode {
            let node = SCNNode()
            node.name = name
            node.simdTransform = parent.simdConvertTransform(Self.frame, from: model)
            parent.addChildNode(node)
            return node
        }
        panel = unit("Cabin_Cluster_Unit", in: body)
        let front = unit("Cabin_Cluster_Cover", in: cover)
        plate = Self.surface(0.030, roughness: 0.62, shader: ClusterShaders.plate)
        lens = SCNMaterial()
        clock = Self.printed(ClusterPrint.clock("00:00"), shader: ClusterShaders.crystal)
        odometer = Self.printed(ClusterPrint.odometer(total: "0", trip: "0.0"), shader: ClusterShaders.crystal)
        matrix = Self.printed(ClusterPrint.matrix(.off, large: false), shader: ClusterShaders.matrix)
        crystals = [clock, odometer]
        buildPlate()
        buildDials()
        buildScreens()
        let merged = fixed.flattenedClone()
        merged.name = "Display.cluster"
        merged.castsShadow = false
        panel.addChildNode(merged)
        buildCover(front)
    }

    private static let frame: simd_float4x4 = {
        var m = simd_float4x4(
            simd_quatf(angle: .pi, axis: [0, 0, 1]) * simd_quatf(angle: .pi / 2, axis: [1, 0, 0]))
        m = m * simd_float4x4(diagonal: [0.001, 0.001, 0.001, 1])
        m.columns.3 = [0.320, -0.384, 0.875, 1]
        return m
    }()

    /// Backlight of the inks, of the crystals, strength of the reflection on the lens.
    func light(ink: CGFloat, crystal: CGFloat, needle: CGFloat, screen: CGFloat, reflection: CGFloat) {
        for material in printed + [plate] { material.emission.intensity = ink }
        for material in crystals { material.emission.intensity = crystal }
        matrix.emission.intensity = screen
        for item in needles.values { item.light(needle) }
        lens.emission.intensity = reflection
    }

    // MARK: Parts

    @discardableResult
    private func add(_ geometry: SCNGeometry, _ material: SCNMaterial, x: Double = 0, y: Double = 0, z: Double = 0, to parent: SCNNode? = nil) -> SCNNode {
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        // This prefix keeps the part out of the fusion of meshes, which cannot see the artwork.
        node.name = "Display.cluster"
        node.position = SCNVector3(x, y, z)
        node.castsShadow = false
        (parent ?? panel).addChildNode(node)
        return node
    }

    private func buildPlate() {
        let holes = CGMutablePath()
        for side in [-1.0, 1.0] { holes.addPath(Self.disc(side * Self.dials, Self.dialY, 53.4)) }
        holes.addPath(Self.podOutline)
        holes.addPath(Self.window)
        holes.addPath(Self.disc(0, 23.8, 5))
        add(Self.slab(Self.outline(-7).subtracting(holes), depth: 5.5, chamfer: 0.45), plate, z: -2.75, to: fixed)
        // Raised border meeting the lens.
        add(Self.loft([(-7.6, -0.3), (-7.0, 0), (-6.4, 0.5), (-3.2, 6.6), (-2.2, 7.4), (2, 7.6)].map { (Self.contour($0.0), $0.1) }), plate, to: fixed)

        for side in [-1.0, 1.0] {
            add(Self.lathe([(53.1, -1.2), (53.1, 0.5), (53.5, 1.0), (54.2, 1.15), (54.9, 0.85), (55.2, 0.2), (55.2, -0.4)], count: 180), satin, x: side * Self.dials, y: Self.dialY, to: fixed)
        }
        add(Self.slab(Self.podOutline.copy(strokingWithWidth: 1.1, lineCap: .round, lineJoin: .round, miterLimit: 2), depth: 1.2, chamfer: 0.35), satin, z: 0.15, to: fixed)
        add(Self.slab(Self.window.copy(strokingWithWidth: 1.4, lineCap: .round, lineJoin: .round, miterLimit: 2), depth: 1.2, chamfer: 0.35), gloss, z: 0.1, to: fixed)
        add(Self.lathe([(4.6, -0.6), (4.7, 0.4), (5.2, 0.65), (5.8, 0.3), (5.9, -0.4)], count: 60), gloss, y: 23.8, to: fixed)

        // Smoked windows. The lamps shine through them.
        add(Self.flat(Self.window), smoke, z: -0.55, to: fixed)
        add(Self.flat(Self.disc(0, 23.8, 5)), smoke, z: -0.3, to: fixed)
        for (lamp, side) in [(ClusterLamp.left, -1.0), (.right, 1)] {
            var fit = CGAffineTransform(translationX: side * 48.2, y: 46.5).scaledBy(x: 0.47, y: 0.47)
            add(Self.flat(ClusterSymbols.path(lamp).copy(using: &fit)!), gloss, z: 0.15, to: fixed)
        }

        // Clock and trip buttons, reaching through the lens.
        for side in [-1.0, 1.0] {
            add(Self.lathe([(0, 25), (1.7, 25), (2.3, 24.6), (2.5, 23.8), (2.5, 3), (3.6, 1.2), (4.1, -0.2)], count: 40), black, x: side * 45, y: -52, to: fixed)
        }
    }

    private func buildDials() {
        for (key, side, art) in [("RPM", -1.0, ClusterArt.shared.tachometer), ("Speed", 1.0, ClusterArt.shared.speedometer)] {
            let face = Self.printed(art, shader: ClusterShaders.dial)
            printed.append(face)
            let disc = SCNPlane(width: ClusterPrint.dial, height: ClusterPrint.dial)
            disc.cornerRadius = ClusterPrint.dial / 2
            disc.cornerSegmentCount = 32
            add(disc, face, x: side * Self.dials, y: Self.dialY, z: Self.floor)
            add(Self.lathe([(0, 2.7), (5.4, 2.6), (6.5, 2.1), (7.05, 1), (7.1, 0), (7.1, -5)], count: 96), black, x: side * Self.dials, y: Self.dialY, to: fixed)
            needles[key] = ClusterNeedle(length: 48.6, tail: 7.4, width: 2.7, floor: Self.floor, z: 3.0, start: ClusterPrint.start,
                                         at: SCNVector3(side * Self.dials, Self.dialY, 0), in: panel)
        }
        let face = Self.printed(ClusterArt.shared.gauges, shader: ClusterShaders.pod)
        printed.append(face)
        add(SCNPlane(width: ClusterPrint.pod.width, height: ClusterPrint.pod.height), face, y: Self.hubY + 14, z: Self.floor)
        // The plate closes the well behind the hubs.
        add(SCNPlane(width: 70, height: 20), gloss, y: Self.hubY - 5, z: Self.floor - 0.4, to: fixed)
        for (key, side) in [("Coolant", -1.0), ("Fuel", 1.0)] {
            add(Self.lathe([(0, 1.9), (4.2, 1.8), (5.3, 1.4), (5.8, 0.4), (5.8, -5)], count: 72), black, x: side * Self.hubs, y: Self.hubY, to: fixed)
            needles[key] = ClusterNeedle(length: 20.8, tail: 3.2, width: 2.1, floor: Self.floor, z: 2.2, start: ClusterPrint.gaugeStart,
                                         at: SCNVector3(side * Self.hubs, Self.hubY, 0), in: panel)
        }
    }

    private func buildScreens() {
        let size = ClusterPrint.lcd
        for (material, side) in [(clock, -1.0), (odometer, 1.0)] {
            let plane = SCNPlane(width: size.width, height: size.height)
            plane.cornerRadius = 1.2
            add(plane, material, x: side * Self.dials, y: Self.dialY - 33, z: Self.floor + 0.3)
            let frame = CGPath(roundedRect: CGRect(x: -size.width / 2 - 0.3, y: -size.height / 2 - 0.3, width: size.width + 0.6, height: size.height + 0.6),
                               cornerWidth: 1.4, cornerHeight: 1.4, transform: nil)
            add(Self.slab(frame.copy(strokingWithWidth: 1.3, lineCap: .round, lineJoin: .round, miterLimit: 2), depth: 1.0, chamfer: 0.3), gloss,
                x: side * Self.dials, y: Self.dialY - 33, z: Self.floor + 0.35, to: fixed)
        }
        screen = add(SCNPlane(width: 1, height: 1), matrix, z: -0.40)
        fit(.small)
    }

    /// The small screen leaves room for the lamps above it, the large one fills the window.
    func fit(_ instruments: Configuration.Instruments) {
        let large = instruments == .large
        let plane = SCNPlane(width: Double(ClusterPrint.columns) * ClusterPrint.pitch, height: Double(ClusterPrint.rows(large)) * ClusterPrint.pitch)
        plane.materials = [matrix]
        screen?.geometry = plane
        screen?.position.y = large ? -17.4 : -34
        screen?.isHidden = instruments == .plain
    }

    private func buildCover(_ parent: SCNNode) {
        lens.lightingModel = .constant
        lens.diffuse.contents = NSColor.black
        lens.emission.contents = NSColor.white
        lens.blendMode = .add
        lens.isDoubleSided = true
        lens.writesToDepthBuffer = false
        lens.shaderModifiers = [.fragment: ClusterShaders.lens]
        // A shallow dome, leaning forward at the bottom.
        let edge = Self.contour(-1.3)
        let rings = (0...18).map { step -> ([SIMD2<Double>], (SIMD2<Double>) -> Double) in
            let s = 1 - 0.9999 * Double(step) / 18
            return (edge.map { $0 * s }, { p in 12.5 + 5.5 * (1 - s * s) + 7 * pow(max(0, 0.35 - p.y / 78), 1.6) })
        }
        let node = add(Self.sheet(rings), lens, to: parent)
        node.renderingOrder = 9
    }

    // MARK: Contours

    private static let podOutline: CGPath = {
        let bar = CGPath(roundedRect: CGRect(x: -40.4, y: 31.2, width: 80.8, height: 16.4), cornerWidth: 3, cornerHeight: 3, transform: nil)
        var path: CGPath = bar
        for side in [-1.0, 1.0] {
            let lobe = disc(side * hubs, hubY, 24.4).intersection(CGPath(rect: CGRect(x: side * hubs - 19, y: 32, width: 38, height: 30), transform: nil))
            path = path.union(lobe).union(disc(side * hubs, hubY, 7.4))
        }
        return path
    }()
    private static let window = CGPath(roundedRect: CGRect(x: -24.5, y: -51.2, width: 49, height: 67.6), cornerWidth: 3, cornerHeight: 3, transform: nil)

    static func disc(_ x: Double, _ y: Double, _ r: Double) -> CGPath {
        CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r), transform: nil)
    }

    /// Same contour as the cowl, see Art/cluster_profile.py. `offset` grows it, in millimetres.
    private static func contour(_ offset: Double) -> [SIMD2<Double>] {
        let nodes: [SIMD2<Double>] = [
            [0, 79], [37, 77], [68, 73], [92, 67], [111, 57], [128, 43], [140, 28], [150, 8], [155, -11], [158, -34], [158.7, -47], [158, -58], [155, -66],
            [151, -71], [145, -74.7], [135, -76], [114, -75], [84, -72], [48, -69], [0, -67],
        ]
        var half = [SIMD2<Double>]()
        for i in 0..<nodes.count - 1 {
            let a = nodes[max(0, i - 1)], b = nodes[i], c = nodes[i + 1], d = nodes[min(nodes.count - 1, i + 2)]
            let left = (c - a) / (i > 0 ? 2 : 1), right = (d - b) / (i + 2 < nodes.count ? 2 : 1)
            for k in 0..<5 {
                let t = Double(k) / 5
                let from = (b * (1 + 2 * t) + left * t) * (1 - t) * (1 - t)
                half.append(from + (c * (3 - 2 * t) - right * (1 - t)) * t * t)
            }
        }
        half.append(nodes.last!)
        let path = half + half.dropFirst().dropLast().reversed().map { [-$0.x, $0.y] }
        return path.indices.map { i in
            let a = path[(i + path.count - 1) % path.count], b = path[(i + 1) % path.count]
            return path[i] + offset * normalize(SIMD2(a.y - b.y, b.x - a.x))
        }
    }
    private static func outline(_ offset: Double) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: contour(offset).map { CGPoint(x: $0.x, y: $0.y) })
        path.closeSubpath()
        return path
    }

    // MARK: Meshes

    static func slab(_ path: CGPath, depth: Double, chamfer: Double) -> SCNGeometry {
        let bezier = NSBezierPath(cgPath: path)
        bezier.flatness = 0.02
        bezier.windingRule = .evenOdd
        let shape = SCNShape(path: bezier, extrusionDepth: depth)
        shape.chamferRadius = chamfer
        shape.chamferMode = .front
        return shape
    }
    private static func flat(_ path: CGPath) -> SCNGeometry {
        let bezier = NSBezierPath(cgPath: path)
        bezier.flatness = 0.02
        return SCNShape(path: bezier, extrusionDepth: 0)
    }

    /// Profile of radius and height, turned around z.
    static func lathe(_ profile: [(Double, Double)], count: Int) -> SCNGeometry {
        loft(profile.map { r, z in
            ((0..<count).map { let a = -2 * .pi * Double($0) / Double(count); return SIMD2(cos(a), sin(a)) * max(r, 0.001) }, z)
        })
    }
    private static func loft(_ loops: [([SIMD2<Double>], Double)]) -> SCNGeometry {
        sheet(loops.map { loop, z in (loop, { _ in z }) })
    }
    /// Quads between closed loops of the same size, clockwise seen from the driver, smooth normals.
    private static func sheet(_ loops: [([SIMD2<Double>], (SIMD2<Double>) -> Double)]) -> SCNGeometry {
        let n = loops[0].0.count
        var points = [SIMD3<Float>](), indices = [Int32]()
        for (loop, height) in loops { points += loop.map { SIMD3(Float($0.x), Float($0.y), Float(height($0))) } }
        var normals = [SIMD3<Float>](repeating: .zero, count: points.count)
        for k in 0..<loops.count - 1 {
            for i in 0..<n {
                let a = k * n + i, b = k * n + (i + 1) % n, c = a + n, d = b + n
                for (p, q, r) in [(a, b, d), (a, d, c)] {
                    indices += [Int32(p), Int32(q), Int32(r)]
                    let face = cross(points[q] - points[p], points[r] - points[p])
                    for v in [p, q, r] { normals[v] += face }
                }
            }
        }
        // The driver always sees the front of every sheet.
        let flip: Float = normals.reduce(0) { $0 + $1.z } < 0 ? -1 : 1
        return SCNGeometry(
            sources: [
                SCNGeometrySource(vertices: points.map { SCNVector3($0) }),
                SCNGeometrySource(normals: normals.map { SCNVector3(simd_length($0) > 0 ? simd_normalize($0) * flip : [0, 0, 1]) }),
            ], elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    }

    // MARK: Materials

    /// `open` is the share of the room light that reaches the part.
    static func surface(_ white: CGFloat, roughness: CGFloat, open: Double = 1, shader: String? = nil) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .physicallyBased
        material.diffuse.contents = NSColor(colorSpace: .extendedSRGB, components: [0.94, 1, 1.05, 1].enumerated().map { $0.offset == 3 ? 1 : pow(white * $0.element, 1 / 2.2) }, count: 4)
        material.roughness.contents = roughness
        material.metalness.contents = 0.0
        material.isDoubleSided = true
        material.shaderModifiers = [.fragment: ClusterShaders.recess, .surface: ClusterShaders.shade(open)]
        if let shader {
            material.emission.contents = NSColor.white
            material.emission.intensity = 0
            material.shaderModifiers?[.surface] = shader
        }
        return material
    }
    private static func metal(_ white: CGFloat, roughness: CGFloat) -> SCNMaterial {
        let material = surface(white, roughness: roughness)
        material.metalness.contents = 0.9
        return material
    }
    private static func printed(_ art: CGImage, shader: String) -> SCNMaterial {
        let material = surface(1, roughness: 0.72, shader: shader)
        show(art, on: material)
        return material
    }
    static func show(_ art: CGImage, on material: SCNMaterial) {
        let picture = SCNMaterialProperty(contents: art)
        picture.mipFilter = .linear
        material.setValue(picture, forKey: "art")
    }
    /// Light added over what lies behind.
    static func glow(_ art: Any) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = NSColor.black
        material.emission.contents = art
        material.emission.mipFilter = .linear
        material.emission.intensity = 0
        material.shaderModifiers = [.fragment: ClusterShaders.light]
        material.blendMode = .add
        material.writesToDepthBuffer = false
        return material
    }
}

/// A red pointer with its shadow and its light on the dial.
@MainActor final class ClusterNeedle {
    /// Keeps the pointers out of the fusion of still parts.
    static let name = "Cabin_Cluster_Pointer"
    let pivot = SCNNode(), shadow = SCNNode()
    private let ink: SCNMaterial, halo: SCNMaterial
    private let start: Double
    private var run = Run(from: 0, goal: 0)

    /// Position over time, in degrees from the first mark. Known at any instant, so a run can be bent without a jump.
    private struct Run {
        var from: Double, goal: Double, full: Double? = nil
        var began = 0.0, length = 0.28
        static let rise = 0.42, fall = 0.5
        static func ease(_ x: Double) -> Double { let x = min(1, max(0, x)); return x * x * (3 - 2 * x) }
        func at(_ time: Double) -> Double {
            let share = min(1, max(0, (time - began) / length))
            guard let full else { return from + (goal - from) * share }
            return share < Self.fall ? from + (full - from) * Self.ease(share / Self.rise) : full + (goal - full) * Self.ease((share - Self.fall) / (1 - Self.fall))
        }
    }

    init(length: Double, tail: Double, width: Double, floor: Double, z: Double, start: Double, at spot: SCNVector3, in panel: SCNNode) {
        self.start = start
        ink = ClusterUnit.surface(0.5, roughness: 0.42)
        ink.diffuse.contents = NSColor(srgbRed: 0.90, green: 0.07, blue: 0.05, alpha: 1)
        ink.emission.contents = NSColor(srgbRed: 1, green: 0.10, blue: 0.045, alpha: 1)
        halo = ClusterUnit.glow(Self.blur(length: length, tail: tail, color: NSColor(srgbRed: 1, green: 0.07, blue: 0.03, alpha: 1), on: .black))

        let body = CGMutablePath()
        body.addArc(center: CGPoint(x: -tail + width / 2, y: 0), radius: width / 2, startAngle: .pi / 2, endAngle: 1.5 * .pi, clockwise: false)
        body.addLine(to: CGPoint(x: length - 0.4, y: -width * 0.23))
        body.addArc(center: CGPoint(x: length - 0.4, y: 0), radius: width * 0.23, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
        body.closeSubpath()
        let blade = SCNNode(geometry: ClusterUnit.slab(body, depth: 0.9, chamfer: 0.32))
        blade.geometry?.materials = [ink]
        blade.position.z = CGFloat(z)

        let size = CGSize(width: length + tail + 16, height: 18)
        func film(_ material: SCNMaterial, z: Double) -> SCNNode {
            let node = SCNNode(geometry: SCNPlane(width: size.width, height: size.height))
            node.geometry?.materials = [material]
            node.position = SCNVector3((length - tail) / 2, 0, z)
            node.renderingOrder = 3
            return node
        }
        let shade = SCNMaterial()
        shade.lightingModel = .constant
        shade.diffuse.contents = Self.blur(length: length, tail: tail, color: NSColor(white: 0, alpha: 0.75), on: .clear)
        shade.writesToDepthBuffer = false
        for node in [pivot, shadow] {
            node.name = Self.name
            node.position = spot
            panel.addChildNode(node)
        }
        pivot.addChildNode(blade)
        pivot.addChildNode(film(halo, z: floor + 0.75))
        shadow.addChildNode(film(shade, z: floor + 0.6))
        shadow.position.x += 0.7
        shadow.position.y -= 2.2
        for node in pivot.childNodes + shadow.childNodes { node.castsShadow = false }
        turn(0)
    }

    func light(_ level: CGFloat) {
        ink.emission.intensity = level
        halo.emission.intensity = level * 0.20
    }

    private func turn(_ degrees: Double) {
        SCNTransaction.begin()
        SCNTransaction.disableActions = true
        for node in [pivot, shadow] { node.eulerAngles.z = (start - degrees) * .pi / 180 }
        SCNTransaction.commit()
    }
    /// `full` first runs to the end of the scale. A reading that comes meanwhile is where that run will end.
    func go(to degrees: Double, full: Double? = nil, animated: Bool, on: Bool = true) {
        guard degrees != run.goal || full != nil || !animated else { return }
        let time = CACurrentMediaTime(), here = run.at(time)
        let climbing = run.full != nil && time < run.began + run.length * Run.fall
        if animated, on, full == nil, climbing {
            run.goal = degrees
        } else {
            let far = abs((full ?? degrees) - here)
            run = Run(from: animated ? here : degrees, goal: degrees, full: animated ? full : nil, began: time, length: full != nil ? 1.5 : on ? 0.28 : 0.28 + far / 500)
        }
        // No picture may be drawn between the end of a run and the start of the next.
        SCNTransaction.lock()
        defer { SCNTransaction.unlock() }
        for node in [pivot, shadow] {
            guard animated else { node.removeAnimation(forKey: "needle"); continue }
            let left = run.began + run.length - time, steps = max(2, Int(left * 60))
            let move = CAKeyframeAnimation(keyPath: "eulerAngles.z")
            move.values = (0...steps).map { (start - run.at(time + left * Double($0) / Double(steps))) * .pi / 180 }
            move.duration = left
            move.fillMode = .backwards
            node.addAnimation(move, forKey: "needle")
        }
        turn(degrees)
    }

    private static func blur(length: Double, tail: Double, color: NSColor, on back: NSColor) -> CGImage {
        let scale = 5.0
        let width = length + tail + 16, height = 18.0
        let ink = CGContext(
            data: nil, width: Int(width * scale), height: Int(height * scale), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ink.setFillColor(back.cgColor)
        ink.fill(CGRect(x: 0, y: 0, width: ink.width, height: ink.height))
        // Only the shadow lands in the picture.
        let away = 4000.0
        ink.setShadow(offset: CGSize(width: away, height: 0), blur: color.alphaComponent < 1 ? 11 : 30, color: color.cgColor)
        ink.setFillColor(.black)
        ink.fill(CGRect(x: 8 * scale - away, y: (height / 2 - 1.1) * scale, width: (length + tail) * scale, height: 2.2 * scale))
        return ink.makeImage()!
    }
}
