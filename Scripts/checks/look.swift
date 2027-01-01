import AppKit
import GolfCore
import SceneKit

/// Renders the real scene without a window, for visual work.
/// look [name=out] [shot=hero|rear|profile|nose|wheel|above|driver|gauges|dashboard|wheelRim|console] [eye=x,y,z target=x,y,z field=30]
///      [night] [inside] [off] [doors] [open=fl,rl by=10] [beam=low|high|parking] [signal=left|right|hazard] [brakes] [color=LY3D] [rims=Star|Six|Mesh|Aristo] [three] [sport] [wheel=0|1] [instruments=plain|small|large]
///      [rpm=2500 speed=90 coolant=90] [lamps=belt,pads|all] [explode=0.6] [size=1600x1000] [quality=detail]
/// Several pictures in one run: separate them with a lone "+". Output: .build/look/<name>.png
@main @MainActor struct Look {
    static func main() async throws {
        _ = NSApplication.shared
        let source = try await ModelSource.shared.load()
        let output = URL(fileURLWithPath: ".build/look", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        for (index, words) in CommandLine.arguments.dropFirst().split(separator: "+").enumerated() {
            try await picture(source, Array(words), index, output)
        }
    }

    static func picture(_ source: SCNScene, _ words: [String], _ index: Int, _ output: URL) async throws {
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
        build.instruments = value("instruments").flatMap(Configuration.Instruments.init)
        build.five = !words.contains("three")
        build.sport = words.contains("sport")
        build.wheel = value("wheel").flatMap { Int($0) }
        var twin = Twin()
        twin.inside = shot.inside
        twin.night = words.contains("night")
        twin.ignition = !words.contains("off")
        twin.brakes = words.contains("brakes")
        if let beam = value("beam") { twin.beam = Twin.Beam(rawValue: beam)! }
        if let signal = value("signal") { twin.signal = Twin.Signal(rawValue: signal)! }
        if words.contains("doors") { for door in Door.allCases { twin[door] = door.limit } }
        if let text = value("open"), let angle = value("by").flatMap(Int.init) { for door in Door.allCases where text.contains(door.rawValue) { twin[door] = angle } }
        let lamps: Set<ClusterLamp> = value("lamps") == "all" ? Set(ClusterLamp.allCases)
            : Set((value("lamps") ?? "").split(separator: ",").compactMap { ClusterLamp(rawValue: String($0)) })
        let needles = value("rpm").map { Sample(rpm: Double($0)!, speed: Double(value("speed") ?? "0")!, coolant: Double(value("coolant") ?? "90")!) }
        let size = (value("size") ?? "1600x1000").split(separator: "x").compactMap { Double($0) }

        let scene = StudioScene()
        let view = SCNView(frame: NSRect(x: 0, y: 0, width: size[0], height: size[1]))
        scene.mount(source, on: view, quality: value("quality") == "detail" ? .detail : .standard)
        var assembly = AssemblyState()
        assembly.amount = value("explode").flatMap(Double.init) ?? 0
        scene.refresh(build: build, twin: twin, assembly: assembly, lamps: lamps, needles: needles)
        if words.contains("fused") {
            for _ in 0..<200 where scene.fusion?.ready != true { try? await Task.sleep(for: .seconds(0.02)) }
        }
        let camera = view.pointOfView!
        camera.simdPosition = SIMD3<Float>(shot.eye)
        camera.simdLook(at: SIMD3<Float>(shot.target), up: [0, 1, 0], localFront: [0, 0, -1])
        camera.camera?.projectionDirection = .vertical
        camera.camera?.fieldOfView = shot.field
        let renderer = SCNRenderer(device: nil, options: nil)
        renderer.scene = view.scene
        renderer.pointOfView = camera
        SCNTransaction.flush()
        let now = CACurrentMediaTime()
        _ = renderer.snapshot(atTime: now, with: CGSize(width: 64, height: 64), antialiasingMode: .none)
        let start = ContinuousClock.now
        let image = renderer.snapshot(atTime: now + 4, with: view.frame.size, antialiasingMode: .multisampling4X)
        let name = value("name") ?? "look-\(index)"
        let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
        try rep.representation(using: .png, properties: [:])!.write(to: output.appending(path: name + ".png"))
        print(output.appending(path: name + ".png").path, start.duration(to: .now))
    }
}
