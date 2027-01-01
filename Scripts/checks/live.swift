import AppKit
import GolfCore
import SwiftUI

/// Drives the full screen instruments in the real window: waiting, start, three layouts by keyboard, alerts, end.
/// live [--size 1080x700] [step prefix…]
@main @MainActor struct Live {
    static var window: NSWindow!
    static let output = URL(fileURLWithPath: ".build/live", isDirectory: true)
    static let w = Workshop()
    static var only = [String]()

    static func main() {
        if CommandLine.arguments.contains("NONE") { exit(0) }
        precondition(ProcessInfo.processInfo.environment["GOLFIV_DATA"] != nil, "Disposable data folder required")
        var arguments = Array(CommandLine.arguments.dropFirst())
        var size = CGSize(width: 1360, height: 860)
        if let index = arguments.firstIndex(of: "--size") {
            let parts = arguments[index + 1].split(separator: "x").compactMap { Double($0) }
            size = CGSize(width: parts[0], height: parts[1])
            arguments.removeSubrange(index...index + 1)
        }
        only = arguments
        try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        window = NSWindow(contentRect: CGRect(origin: CGPoint(x: 80, y: 80), size: size), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.contentViewController = NSHostingController(rootView: Shell(w: w).preferredColorScheme(.light).tint(Theme.indigo).environment(\.locale, fr))
        window.setContentSize(size)
        window.orderFront(nil)
        Task {
            await tour()
            exit(0)
        }
        app.run()
    }

    static func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    static func shoot(_ name: String) {
        let path = output.appending(path: name + ".png").path
        photograph(window, to: path)
        print(name, FileManager.default.fileExists(atPath: path) ? "ok" : "NOT CAPTURED", w.error.map { "ERROR " + $0 } ?? "")
        w.error = nil
    }

    // MARK: Pointer and keyboard, sent to the window like the real ones

    static func mouse(_ type: NSEvent.EventType, _ x: Double, _ y: Double, delta: CGSize = .zero) {
        let height = window.contentView!.bounds.height
        let cg = CGEvent(mouseEventSource: nil, mouseType: type == .leftMouseDown ? .leftMouseDown : type == .leftMouseUp ? .leftMouseUp : .leftMouseDragged, mouseCursorPosition: .zero, mouseButton: .left)
        _ = cg
        let event = NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: height - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        NSApp.postEvent(event, atStart: false)
    }
    static func click(_ x: Double, _ y: Double) async {
        mouse(.leftMouseDown, x, y)
        await wait(0.05)
        mouse(.leftMouseUp, x, y)
        await wait(0.9)
    }
    static func escape() async {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            NSApp.postEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!, atStart: false)
        }
        await wait(0.9)
    }
    static func expect(_ name: String, _ good: Bool) { print(good ? "PASS" : "FAIL ERROR", name) }

    static func key(_ code: UInt16, _ text: String) async {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            NSApp.postEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!, atStart: false)
        }
        await wait(0.9)
    }
    static func beat() async {
        let second = w.drive.current?.samples.last?.second
        while w.drive.current?.samples.last?.second == second { await wait(0.02) }
    }
    /// Processor share of this application, screenshots excluded.
    static func load(_ name: String) async {
        func used() -> Double {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
        }
        let before = used()
        await wait(4)
        print("CPU", name, Int((used() - before) / 4 * 100), "%")
    }
    static func needles(_ view: NSView) -> [LiveNeedleView] { ((view as? LiveNeedleView).map { [$0] } ?? []) + view.subviews.flatMap(needles) }
    /// Follows a needle frame by frame through sharp changes. It must stay between the old and the new value, give or take the spring.
    static func follow() async {
        let view = LiveNeedleView(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
        let bench = NSWindow(contentRect: CGRect(x: 60, y: 60, width: 300, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
        bench.isReleasedWhenClosed = false
        bench.contentView = view
        bench.orderFront(nil)
        func look(_ share: Double) -> LiveNeedle.Look {
            .init(share: share, zero: 0, low: nil, high: nil, color: .red, sweeping: false, still: false, side: 300)
        }
        view.show(look(0))
        // The 3D scene is still opening behind.
        await wait(3)
        var before = 0.0, worst = 0.0, frames = 0, line = ""
        for next in [0.1, 0.6, 0.15, 0.95, 0.2, 1, 0, 0.5, 0.18, 0.16, 0.7] {
            view.show(look(next))
            var seen = [Double]()
            let end = Date().addingTimeInterval(1)
            while Date() < end { await wait(0.008); seen.append(view.shown) }
            let low = min(before, next), high = max(before, next)
            worst = max(worst, seen.map { max(low - $0, $0 - high) }.max()! / max(0.01, high - low))
            frames += seen.count
            // A needle that jumps would pass too: it has to be seen on the way.
            if abs(next - before) > 0.1, seen.filter({ $0 > low + 0.02 && $0 < high - 0.02 }).count < 5 { expect("the needle travels to \(next)", false) }
            if next == 0.95 { line = stride(from: 0, to: seen.count, by: max(1, seen.count / 14)).map { String(format: "%.2f", seen[$0]) }.joined(separator: " ") }
            if abs(seen.last! - next) > 0.004 { expect("the needle reaches \(next), seen \(seen.last!)", false) }
            before = next
        }
        bench.close()
        print("Needle from 0.15 to 0.95:", line)
        expect(String(format: "needle between two readings, %d instants, worst overshoot %.1f %% of the change", frames, worst * 100), worst < 0.03)
    }
    /// The same on the page itself, over real readings.
    static func followPage() async {
        var worst = 0.0, way = 0
        for _ in 0..<6 {
            await beat()
            let views = needles(window.contentView!).filter { $0.window != nil }
            let start = views.map(\.shown)
            var seen = views.map { _ in [Double]() }
            for _ in 0..<80 { for (index, view) in views.enumerated() { seen[index].append(view.shown) }; await wait(0.01) }
            for (index, list) in seen.enumerated() {
                let end = list.last!, span = max(0.02, abs(end - start[index]))
                if span > 0.05 { way = max(way, Set(list.map { Int($0 * 500) }).count) }
                worst = max(worst, max(list.max()! - max(start[index], end), min(start[index], end) - list.min()!) / span)
            }
        }
        expect(String(format: "needles on the page go straight to the reading, worst excess %.1f %%, up to %d positions on the way", worst * 100, way), worst < 0.15 && way > 5)
    }
    static func step(_ name: String) { if only.isEmpty || only.contains(where: name.hasPrefix) { shoot(name) } }

    static func tour() async {
        w.vehicle.engine = "AJM"
        w.welcome = false
        let suffix = "-\(Int(window.frame.width))"
        if only.isEmpty || only.contains("needle") { await follow() }
        w.path = [.drive, .live]
        await wait(1.5)
        step("1-sans-cable" + suffix)
        w.use(.demo)
        await wait(0.8)
        step("2-attente" + suffix)
        if only.isEmpty { await load("waiting") }
        w.startDrive()
        await wait(0.55)
        step("3-allumage" + suffix)
        if only.isEmpty { await wait(3); await followPage(); await wait(1) } else { await wait(10) }
        step("4-compteurs" + suffix)
        if only.isEmpty { await load("dials") }
        // French keyboard: the unshifted digit row types & é ".
        await key(19, "é")
        expect("key 2 shows the engine", LiveModel.layout == .engine)
        step("5-moteur" + suffix)
        await key(20, "\"")
        expect("key 3 shows the timer", LiveModel.layout == .timer)
        step("6-chrono-en-cours" + suffix)
        await wait(5)
        w.demoTime = 44
        await wait(14)
        step("7-chrono" + suffix)
        await key(18, "&")
        expect("key 1 shows the dials", LiveModel.layout == .dials)
        await beat()
        w.drive.append(Sample(rpm: 5_300, speed: 96, coolant: 109, intake: 48, pressure: 235, flow: 131, load: 100))
        await wait(0.7)
        step("8-alertes" + suffix)
        LiveModel.patience = 0.2
        await wait(1.8)
        step("9-silence" + suffix)
        LiveModel.patience = 3
        await wait(1.2)
        expect("no mark appears by itself \(w.drive.current?.marks ?? [:])", w.drive.current?.marks.isEmpty == true)
        w.drive.mark("Bruit")
        await beat()
        // The chip next to the edge of the window, then again within the same second.
        await click(Double(window.frame.width) - 32 - 45, 14 + 28 + 44 + 10 + 17)
        expect("a click places a named mark", w.drive.current?.marks.values.contains("Voyant") == true)
        step("10-repere" + suffix)
        await wait(1)
        w.drive.stop()
        await wait(2)
        if case .trip = w.place { expect("the trip opens at the end", true) } else { expect("the trip opens at the end", false) }
        await wait(1)
        step("11-arrivee" + suffix)
        // Leaving during a recording keeps the trip.
        let kept = w.drive.headers.count
        w.path = [.drive, .live]
        await wait(1)
        w.startDrive()
        await wait(2.5)
        await escape()
        await wait(1.5)
        expect("leaving keeps the trip", w.place == .drive && !w.drive.recording && w.drive.headers.count == kept + 1)
    }
}
