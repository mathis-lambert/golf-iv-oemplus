import AppKit
import GolfCore
import Metal
import SceneKit

/// Exercise the same loader, material copies and visibility paths as the SwiftUI viewport.
@main @MainActor struct ReviewViewport {
    static func main() async throws {
        _ = NSApplication.shared
        let now = ContinuousClock.now
        let template = try await ModelSource.shared.load()
        let cached = try await ModelSource.shared.load()
        precondition(template === cached)
        let loaded = ContinuousClock.now
        let scene = StudioScene()
        let view = StudioView(frame: NSRect(x: 0, y: 0, width: 1100, height: 650))
        scene.mount(template, on: view)
        let mounted = ContinuousClock.now
        print("Read", now.duration(to: loaded), "mount", loaded.duration(to: mounted))
        print("Glass", scene.materials!.front.count, scene.materials!.rear.count, scene.materials!.hatch.count, "tyres", scene.tyres.count)
        precondition(!scene.materials!.front.isEmpty && !scene.materials!.rear.isEmpty && !scene.materials!.hatch.isEmpty)
        let renderer = SCNRenderer(device: nil, options: nil)
        renderer.scene = view.scene
        guard let camera = view.pointOfView, let model = scene.shell else {
            preconditionFailure("Missing camera or car")
        }
        renderer.pointOfView = camera
        let output = URL(fileURLWithPath: ".build/scene-checks", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        var config = Configuration()
        var twin = Twin()
        func update() {
            scene.assembly?.apply(AssemblyState(), build: config)
            scene.doors?.apply(twin, five: config.five, exploded: false)
            scene.refresh(build: config, twin: twin, assembly: AssemblyState(), lamps: [], needles: nil)
            scene.actuators?.update(twin, rear: config.wiper, exploded: false)
            scene.spill?.apply(twin, hidden: false, build: config)
            scene.apply(config)
        }
        func shot(_ name: String, yaw: Double = -0.75) throws {
            update()
            model.parent?.eulerAngles.y = yaw
            camera.camera?.fieldOfView = 35
            camera.position = SCNVector3(0, 1.65, 6.3)
            camera.look(at: SCNVector3(0, 0.7, 0))
            SCNTransaction.flush()
            let image = renderer.snapshot(
                atTime: CACurrentMediaTime() + 1,
                with: view.frame.size, antialiasingMode: .multisampling4X)
            guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.96])
            else {
                preconditionFailure("Unable to capture viewport")
            }
            // Metal uses saturated magenta when a material fails to compile.
            for x in stride(from: 5, to: rep.pixelsWide, by: 13) {
                for y in stride(from: 5, to: rep.pixelsHigh, by: 13) {
                    if let p = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) {
                        precondition(
                            !(p.redComponent > 0.72 && p.greenComponent < 0.15 && p.blueComponent > 0.72),
                            "Shader compilation failed in " + name)
                    }
                }
            }
            try data.write(to: output.appending(path: name + ".jpg"))
        }
        if CommandLine.arguments.contains("--film") {
            let folder = output.appending(path: "tour", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            camera.camera?.fieldOfView = 34
            let nowTime = CACurrentMediaTime()
            let fps = 30.0
            for frame in 0..<540 {
                try autoreleasepool {
                    let t = Double(frame) / fps
                    func smooth(_ a: Double, _ b: Double) -> Double {
                        let p = max(0, min(1, (t - a) / (b - a)))
                        return p * p * (3 - 2 * p)
                    }
                    let angle =
                        -0.24 - smooth(0, 5.60) * 1.24 - smooth(7.5, 12.25) * 0.43 - smooth(12.25, 17.98) * 1.67
                    twin[.fl] = Int(round(53 * (smooth(4.35, 5.6) - smooth(8.15, 9.12))))
                    twin[.rl] = Int(round(45 * (smooth(5.35, 6.6) - smooth(7.4, 8.35))))
                    twin.beam = (t > 1 && t < 4.1) ? .low : .off
                    for lamp in Lamp.allCases
                    where [.frontIndicator, .rearIndicator, .repeater].contains(lamp.function)
                        && lamp.side == .left
                    {
                        twin.set(
                            lamp,
                            lit: (t > 1.82 && t < 5.05 || t > 12.2 && t < 14.1)
                                && (t * 1.52).truncatingRemainder(dividingBy: 1) < 0.53)
                    }
                    twin.brakes = t > 14.1 && t < 17.3
                    if frame == 320 {
                        config.rims = .aristo
                        config.fitment.front = 10
                        config.fitment.rear = 15
                    }
                    config.glazing.rear = 16 + Int(55 * smooth(10.55, 11.50))
                    config.glazing.hatch = 16 + Int(45 * smooth(10.55, 11.50))
                    let z =
                        5.53 + smooth(0.90, 4.0) * 0.72 + smooth(3.90, 6.1) * 0.56 - smooth(8.4, 10.48) * 0.99
                        - smooth(12.4, 15.8) * 0.73 + smooth(15.8, 18) * 0.33
                    camera.position = SCNVector3(
                        0, 1.22 + 0.74 * smooth(3, 7.15) - 0.58 * smooth(7.5, 11.1) + 0.29 * smooth(12.25, 17),
                        z)
                    camera.look(at: SCNVector3(0, 0.70, 0))
                    SCNTransaction.begin()
                    SCNTransaction.disableActions = true
                    update()
                    model.parent?.eulerAngles.y = angle
                    SCNTransaction.commit()
                    SCNTransaction.flush()
                    let image = renderer.snapshot(
                        atTime: nowTime + t, with: CGSize(width: 1600, height: 900),
                        antialiasingMode: .multisampling4X)
                    guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                        let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.98])
                    else { fatalError() }
                    try data.write(to: folder.appending(path: String(format: "%04d.jpg", frame)))
                }
            }

            return
        }
        try shot("studio")
        if CommandLine.arguments.contains("--benchmark") {
            for quality in [StudioQuality.standard, .detail, .fast] {
                model.enumerateChildNodes { node, _ in
                    if node.geometry != nil { node.castsShadow = quality.castsShadow(node) }
                }
                let sun = view.scene!.rootNode.childNodes.compactMap(\.light).first!
                sun.castsShadow = quality != .fast
                sun.shadowSampleCount = quality == .detail ? 12 : 5
                let size: CGFloat = quality == .detail ? 2048 : 1536
                sun.shadowMapSize = .init(width: size, height: size)
                camera.camera?.screenSpaceAmbientOcclusionIntensity = quality == .fast ? 0 : 1.4
                camera.camera?.bloomIntensity = 0
                print(quality.rawValue)
                try shot("rotation-" + quality.rawValue)
                try benchmark(renderer, pivot: model.parent!)
            }
        }
        let first = scene.materials!.front[0].transparency
        let other = StudioScene()
        let second = StudioView(frame: view.frame)
        other.mount(template, on: second)
        other.apply(config)
        config.glazing.front = 35
        config.glazing.rear = 85
        config.glazing.hatch = 72
        config.fitment.front = 12
        config.fitment.rear = 18
        config.shortMast = true
        for five in [false, true] {
            config.five = five
            for rim in Configuration.Rims.allCases {
                config.rims = rim
                for alternate in [false, true] {
                    config.fitment.alternate = alternate
                    update()
                    let tyres = scene.tyres.filter { !$0.0.isHidden }
                    precondition(tyres.count >= 4 && tyres.allSatisfy { $0.1 == rim.tag && $0.2 == alternate })
                    precondition(scene.groups[five ? "Three" : "Five"]?.allSatisfy(\.isHidden) == true)
                    precondition(scene.groups["AerialShort"]?.allSatisfy { !$0.isHidden } == true)
                    precondition(scene.groups["AerialLong"]?.allSatisfy(\.isHidden) == true)
                }
            }
        }
        precondition(scene.materials!.front.allSatisfy { abs($0.transparency - 0.35) < 0.001 })
        precondition(scene.materials!.rear.allSatisfy { abs($0.transparency - 0.85) < 0.001 })
        precondition(scene.materials!.hatch.allSatisfy { abs($0.transparency - 0.72) < 0.001 })
        precondition(first == other.materials!.front[0].transparency && first != scene.materials!.front[0].transparency)
        twin.brakes = true
        try shot("surteinte", yaw: -2.37)
        twin[.fl] = 45
        twin[.rl] = 50
        try shot("quatre-portes", yaw: -1.96)
        config.five = false
        try shot("trois-portes", yaw: -1.88)
        let begin = ContinuousClock.now
        for step in 0..<900 {
            model.parent?.eulerAngles.y = Double(step) / 100
            update()
        }
        print("900 camera changes (CPU updates, no GPU rendering)", begin.duration(to: .now))
        print("Viewport OK")
    }
    /// A rotating 1440 × 900 offscreen render. Excludes SwiftUI, compositing and presentation.
    static func benchmark(_ renderer: SCNRenderer, pivot: SCNNode) throws {
        guard let device = renderer.device, let queue = device.makeCommandQueue() else {
            throw CocoaError(.featureUnsupported)
        }
        let width = 1440
        let height = 900
        let target = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm_srgb, width: width,
            height: height, mipmapped: false)
        target.storageMode = .private
        target.usage = [.renderTarget, .shaderRead]
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = device.makeTexture(descriptor: target)
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        target.pixelFormat = .depth32Float
        pass.depthAttachment.texture = device.makeTexture(descriptor: target)
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        let viewport = CGRect(x: 0, y: 0, width: width, height: height)
        var samples = [Double]()
        let start = CACurrentMediaTime()
        var measurement = start
        for frame in -12..<180 {
            let buffer = queue.makeCommandBuffer()!
            pivot.eulerAngles.y = .pi * CGFloat(frame) / 90
            SCNTransaction.flush()
            if frame == 0 { measurement = CACurrentMediaTime() }
            renderer.render(
                atTime: start + Double(frame + 12) / 60, viewport: viewport, commandBuffer: buffer,
                passDescriptor: pass)
            buffer.commit()
            buffer.waitUntilCompleted()
            if let error = buffer.error { throw error }
            if frame >= 0 { samples.append(1000 * (buffer.gpuEndTime - buffer.gpuStartTime)) }
        }
        let elapsed = CACurrentMediaTime() - measurement
        samples.sort()
        print(
            "Metal 1440x900 1x · 180 frames · GPU median", samples[90], "ms, P95", samples[171],
            "ms · total", elapsed, "s")
    }
}
