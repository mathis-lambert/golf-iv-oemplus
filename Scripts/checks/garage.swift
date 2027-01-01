import AppKit
import GolfCore
import SceneKit

/// Renders the real scene without a window, for visual work.
/// look [name=out] [shot=hero|rear|profile|nose|wheel|above|driver|gauges|dashboard|wheelRim|console] [eye=x,y,z target=x,y,z field=30]
///      [night] [inside] [off] [doors] [beam=low|high|parking] [signal=left|right|hazard] [brakes] [color=LY3D] [rims=Star|Six|Mesh|Aristo] [three] [sport]
///      [rpm=2500 speed=90 coolant=90] [lamps=belt,pads|all] [explode=0.6] [size=1600x1000] [quality=detail]
/// Several pictures in one run: separate them with a lone "+". Output: .build/look/<name>.png
@main @MainActor struct Garage {
    static func main() async throws {
        _ = NSApplication.shared
        let source = try await ModelSource.shared.load()
        let output = URL(fileURLWithPath: ".build/look", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for (index, words) in CommandLine.arguments.dropFirst().split(separator: "+").enumerated() {
            try picture(source, Array(words), index, output)
        }
    }

    static func picture(_ source: SCNScene, _ words: [String], _ index: Int, _ output: URL) throws {
        func value(_ key: String) -> String? { words.first { $0.hasPrefix(key + "=") }.map { String($0.dropFirst(key.count + 1)) } }
        func vector(_ key: String) -> SIMD3<Double>? {
            value(key).map { $0.split(separator: ",").compactMap { Double($0) } }.flatMap { $0.count == 3 ? SIMD3($0[0], $0[1], $0[2]) : nil }
        }
        let shots: [String: Shot] = [
            "hero": .hero, "rear": .rear, "profile": .profile, "nose": .nose, "wheel": .wheel, "above": .above, "driver": .driver,
            "gauges": .gauges, "dashboard": .dashboard, "wheelRim": .wheelRim, "console": .console,
        ]
        var shot = shots[value("shot") ?? "hero"]!
        if let eye = vector("eye"), let target = vector("target") {
            shot = Shot(from: eye, to: target, field: value("field").flatMap(Double.init) ?? 30)
            shot.inside = words.contains("inside")
        }
        var build = Configuration()
        if let color = value("color") { build.color = color }
        if let rims = value("rims") { build.rims = Configuration.Rims.allCases.first { $0.tag == rims }! }
        build.five = !words.contains("three")
        build.sport = words.contains("sport")
        var twin = Twin()
        twin.inside = shot.inside
        twin.night = words.contains("night")
        twin.ignition = !words.contains("off")
        twin.brakes = words.contains("brakes")
        if let beam = value("beam") { twin.beam = Twin.Beam(rawValue: beam)! }
        if let signal = value("signal") { twin.signal = Twin.Signal(rawValue: signal)! }
        if words.contains("doors") { for door in Door.allCases { twin[door] = door.limit } }
        let lamps: Set<ClusterLamp> = value("lamps") == "all" ? Set(ClusterLamp.allCases)
            : Set((value("lamps") ?? "").split(separator: ",").compactMap { ClusterLamp(rawValue: String($0)) })
        let needles = value("rpm").map { Sample(rpm: Double($0)!, speed: Double(value("speed") ?? "0")!, coolant: Double(value("coolant") ?? "90")!) }
        let size = (value("size") ?? "1600x1000").split(separator: "x").compactMap { Double($0) }

        let scene = StudioScene()
        let view = SCNView(frame: NSRect(x: 0, y: 0, width: size[0], height: size[1]))
        let mounting = ContinuousClock.now
        scene.mount(source, on: view, quality: value("quality") == "detail" ? .detail : value("quality") == "fast" ? .fast : .standard)
        if words.contains("time") { print("mount", mounting.duration(to: .now), ".png") }
        var assembly = AssemblyState()
        assembly.amount = value("explode").flatMap(Double.init) ?? 0
        scene.refresh(build: build, twin: twin, assembly: assembly, lamps: lamps, needles: needles)
        let camera = view.pointOfView!
        camera.simdPosition = SIMD3<Float>(shot.eye)
        camera.simdLook(at: SIMD3<Float>(shot.target), up: [0, 1, 0], localFront: [0, 0, -1])
        camera.camera?.projectionDirection = .vertical
        camera.camera?.fieldOfView = shot.field
        if let shift = value("shift").flatMap(Double.init) {
            let c = camera.camera!, aspect = size[0] / size[1]
            camera.simdPosition = SIMD3<Float>(shot.target + (shot.eye - shot.target) * max(1, 1.22 / (aspect * (1 - shift))))
            let half = tan(shot.field * .pi / 360), near = c.zNear, far = c.zFar
            var m = SCNMatrix4()
            m.m11 = 1 / (half * aspect); m.m22 = 1 / half; m.m31 = -shift
            m.m33 = -(far + near) / (far - near); m.m34 = -1; m.m43 = -2 * far * near / (far - near)
            c.projectionTransform = m
        }
        if words.contains("ball") {
            scene.shell!.isHidden = true
            let ball = SCNNode(geometry: SCNSphere(radius: 0.9))
            let m = ball.geometry!.firstMaterial!
            m.lightingModel = .physicallyBased; m.metalness.contents = 1.0; m.roughness.contents = 0.02; m.diffuse.contents = NSColor.white
            ball.position.y = 1
            view.scene!.rootNode.addChildNode(ball)
        }
        if let hide = value("hide") { view.scene!.rootNode.enumerateChildNodes { n, _ in if n.name?.hasPrefix(hide) == true { n.isHidden = true } } }
        if let only = value("only") {
            view.scene!.background.contents = NSColor.systemPink
            scene.shell!.isHidden = true
            view.scene!.rootNode.enumerateChildNodes { n, _ in if n.geometry != nil && n.name?.hasPrefix(only) != true { n.isHidden = true } }
        }
        if words.contains("list") { view.scene!.rootNode.enumerateChildNodes { n, _ in if n.name?.hasPrefix("Garage") == true { print(n.name!, n.boundingBox, n.geometry?.elements.count ?? 0, ".png") } } }
        if words.contains("noao") { camera.camera!.screenSpaceAmbientOcclusionIntensity = 0 }
        if words.contains("nomirror") { view.scene!.rootNode.enumerateChildNodes { n, _ in (n.geometry as? SCNFloor)?.reflectivity = 0 } }
        if words.contains("nocar") { scene.shell!.isHidden = true }
        if words.contains("noroom") { view.scene!.rootNode.enumerateChildNodes { n, _ in if n.name?.hasPrefix("Garage") == true { n.isHidden = true } } }
        let renderer = SCNRenderer(device: nil, options: nil)
        renderer.scene = view.scene
        renderer.pointOfView = camera
        SCNTransaction.flush()
        let now = CACurrentMediaTime()
        _ = renderer.snapshot(atTime: now, with: CGSize(width: 64, height: 64), antialiasingMode: .none)
        if words.contains("time") { try clock(renderer, view.frame.size, value("quality") ?? "standard") }
        let start = ContinuousClock.now
        var moment = now + 4
        if let fade = value("fade").flatMap(Double.init) {
            twin.night.toggle()
            scene.refresh(build: build, twin: twin, assembly: assembly, lamps: lamps, needles: needles)
            SCNTransaction.flush()
            moment = CACurrentMediaTime() + fade
        }
        if let late = value("late").flatMap(Double.init) { moment = CACurrentMediaTime() + late }
        let image = renderer.snapshot(atTime: moment, with: view.frame.size, antialiasingMode: .multisampling4X)
        let name = value("name") ?? "look-\(index)"
        let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
        try rep.representation(using: .png, properties: [:])!.write(to: output.appending(path: name + ".png"))
        print(output.appending(path: name + ".png").path, start.duration(to: .now))
    }

    /// Median GPU and CPU time of a frame at twice the size, like a Retina window.
    static func clock(_ renderer: SCNRenderer, _ size: CGSize, _ quality: String) throws {
        let device = renderer.device!, queue = device.makeCommandQueue()!
        let samples = quality == "fast" ? 1 : quality == "detail" ? 4 : 2
        renderer.autoenablesDefaultLighting = false
        func texture(_ format: MTLPixelFormat, _ count: Int) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: Int(size.width) * 2, height: Int(size.height) * 2, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            d.sampleCount = count
            if count > 1 { d.textureType = .type2DMultisample }
            return device.makeTexture(descriptor: d)!
        }
        let color = texture(.bgra8Unorm_srgb, 1), many = samples > 1 ? texture(.bgra8Unorm_srgb, samples) : nil, depth = texture(.depth32Float, samples)
        var gpu = [Double](), cpu = [Double]()
        for i in 0..<40 {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = many ?? color
            if many != nil { pass.colorAttachments[0].resolveTexture = color }
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = many == nil ? .store : .multisampleResolve
            pass.depthAttachment.texture = depth
            pass.depthAttachment.loadAction = .clear
            let buffer = queue.makeCommandBuffer()!
            let begin = CACurrentMediaTime()
            renderer.render(atTime: CACurrentMediaTime() + Double(i) / 60, viewport: CGRect(x: 0, y: 0, width: size.width * 2, height: size.height * 2), commandBuffer: buffer, passDescriptor: pass)
            cpu.append(CACurrentMediaTime() - begin)
            buffer.commit()
            buffer.waitUntilCompleted()
            gpu.append(buffer.gpuEndTime - buffer.gpuStartTime)
        }
        if let url = Bundle.module.url(forResource: "GarageNight", withExtension: "hdr") {
            renderer.scene!.lightingEnvironment.contents = url
            let begin = CACurrentMediaTime()
            _ = renderer.snapshot(atTime: begin, with: CGSize(width: 64, height: 64), antialiasingMode: .none)
            print("night reflections ready in", (CACurrentMediaTime() - begin) * 1000, "ms .png")
        }
        gpu.sort(); cpu.sort()
        print(String(format: "GPU min %.2f median %.2f ms, CPU min %.2f median %.2f ms", gpu[0] * 1000, gpu[20] * 1000, cpu[0] * 1000, cpu[20] * 1000), "TIME.png")
        var draws = 0, mirrored = 0
        renderer.scene!.rootNode.enumerateHierarchy { node, _ in
            var up: SCNNode? = node
            while let n = up { if n.isHidden { return }; up = n.parent }
            let n = node.geometry?.elements.count ?? 0
            draws += n
            if node.categoryBitMask & 1 != 0 { mirrored += n }
        }
        print("draws", draws, "mirrored", mirrored, "DRAWS.png")
    }
}
