import AppKit
import GolfCore
import SceneKit
import SwiftUI

/// Cost of what happens on every pointer move and every frame, in a real window on throwaway data.
@main @MainActor struct Pace {
    static func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
    static func studio(_ view: NSView) -> StudioView? { (view as? StudioView) ?? view.subviews.lazy.compactMap(studio).first }
    static func summary(_ name: String, _ values: [Double]) {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return }
        func at(_ share: Double) -> String { String(format: "%.2f", sorted[min(sorted.count - 1, Int(Double(sorted.count) * share))]) }
        print("\(name): median \(at(0.5)) ms, 95 % \(at(0.95)) ms, worst \(at(1)) ms (\(sorted.count))")
    }
    static func milliseconds(_ job: () -> Void) -> Double {
        let start = CACurrentMediaTime()
        job()
        return (CACurrentMediaTime() - start) * 1000
    }

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { await run(); exit(0) }
        app.run()
    }

    static func run() async {
        let w = Workshop()
        let window = NSWindow(contentRect: NSRect(x: 60, y: 60, width: 1360, height: 860), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: Shell(w: w).preferredColorScheme(.light))
        let start = CACurrentMediaTime()
        window.orderFrontRegardless()
        let door = Watch()
        window.contentView?.displayLink(target: door, selector: #selector(Watch.tick(_:))).add(to: .main, forMode: .common)
        var ticks = [Double](), before = CACurrentMediaTime()
        while w.stage.loading != .ready { await wait(0.005); ticks.append((CACurrentMediaTime() - before) * 1000); before = CACurrentMediaTime() }
        summary("Main thread while opening", ticks)
        print(String(format: "Opening: %.2f s", CACurrentMediaTime() - start))
        w.welcome = false
        await wait(3)
        let view = studio(window.contentView!)!
        var nodes = 0, elements = 0, triangles = 0
        view.scene!.rootNode.enumerateHierarchy { node, stop in
            var parent: SCNNode? = node
            while let item = parent { if item.isHidden { return }; parent = item.parent }
            guard let shape = node.geometry, node.categoryBitMask & view.pointOfView!.camera!.categoryBitMask != 0 else { return }
            nodes += 1
            elements += shape.elementCount
            triangles += shape.elements.reduce(0) { $0 + $1.primitiveCount }
        }
        print("Visible: \(nodes) meshes, \(elements) elements, \(triangles) triangles")
        // At rest: memory held and processor used, nothing should move.
        func effort() -> (cpu: Double, memory: Double) {
            var use = rusage_info_v4()
            _ = withUnsafeMutablePointer(to: &use) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) } }
            var base = mach_timebase_info_data_t()
            mach_timebase_info(&base)
            return (Double(use.ri_user_time + use.ri_system_time) * Double(base.numer) / Double(base.denom) / 1e9, Double(use.ri_phys_footprint) / 1_048_576)
        }
        await wait(14)  // The last textures and shaders are prepared after the door has opened.
        let early = effort()
        await wait(4)
        let late = effort()
        print(String(format: "At rest: %.1f %% of one core, %.0f MB", (late.cpu - early.cpu) / 4 * 100, late.memory))
        // Pointer over the car.
        var probes = [Double]()
        for x in stride(from: 560.0, to: 1240, by: 40) {
            for y in stride(from: 260.0, to: 600, by: 40) { probes.append(milliseconds { _ = view.part(at: CGPoint(x: x, y: y)) }) }
        }
        summary("Pointer probe", probes)
        // Main thread while something moves.
        let watch = Watch()
        view.window?.contentView?.displayLink(target: watch, selector: #selector(Watch.tick(_:))).add(to: .main, forMode: .common)
        func moving(_ name: String, seconds: Double = 1.6, _ act: () -> Void) async {
            watch.gaps = []
            act()
            await wait(seconds)
            summary(name, watch.gaps)
        }
        await moving("Resting") {}
        await moving("Menu to page") { w.path = [.garage] }
        await moving("Page to page") { w.path = [.garage, .paint] }
        await moving("Colour") { w.garage.current.color = "LY3D" }
        await moving("Camera flight") { w.stage.look(.rear) }
        await moving("Into the cabin") { w.path = [.program] }
        await moving("Back home") { w.path = [] }
        for _ in 0..<2 {
            await moving("Pointer label") {
                Task { for step in 0..<90 { w.stage.hovered = .headlamp; w.stage.pointer = CGPoint(x: 600 + step * 4, y: 400 + step); await wait(1 / 120) }; w.stage.hovered = nil }
            }
        }
        // `pace loop` repeats the costly changes, for a profiler.
        if CommandLine.arguments.contains("loop") {
            print("LOOP \(getpid())"); fflush(stdout)
            for turn in 0..<5 {
                await moving("Colour \(turn)", seconds: 0.7) { w.garage.current.color = turn % 2 == 0 ? "LB5N" : "LY3D" }
                await moving("Cabin \(turn)", seconds: 0.7) { w.path = [.program] }
                await moving("Outside \(turn)", seconds: 0.7) { w.path = [.garage, .paint] }
            }
            return
        }
        // Drawing cost on the graphics chip, with other work on the Mac kept out as far as possible.
        for (name, place) in [("outside", [Place]()), ("cabin", [.program]), ("instruments", [.drive])] {
            w.path = place
            await wait(2.5)
            let device = view.device!, queue = device.makeCommandQueue()!
            let renderer = SCNRenderer(device: device, options: nil)
            renderer.scene = view.scene
            renderer.pointOfView = view.pointOfView
            let shape = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: 2720, height: 1720, mipmapped: false)
            shape.usage = [.renderTarget, .shaderRead]
            shape.storageMode = .private
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = device.makeTexture(descriptor: shape)
            pass.colorAttachments[0].loadAction = .clear
            var chip = [Double](), main = [Double]()
            for index in 0..<30 {
                let buffer = queue.makeCommandBuffer()!
                main.append(milliseconds { renderer.render(atTime: Double(index) / 60, viewport: CGRect(x: 0, y: 0, width: 2720, height: 1720), commandBuffer: buffer, passDescriptor: pass) })
                buffer.commit()
                await buffer.completed()
                chip.append((buffer.gpuEndTime - buffer.gpuStartTime) * 1000)
            }
            summary("Graphics chip, \(name)", Array(chip.dropFirst(6)))
            summary("Preparation, \(name)", Array(main.dropFirst(6)))
        }
    }

    final class Watch: NSObject {
        var gaps = [Double]()
        private var last = 0.0
        @objc func tick(_ link: CADisplayLink) {
            let now = CACurrentMediaTime()
            if last > 0 { gaps.append((now - last) * 1000) }
            last = now
        }
    }
}
