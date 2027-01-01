import AppKit
import GolfCore
import Tuning
import SceneKit
import SwiftUI

/// Opens the real window on empty data, walks through the pages with the demonstration car and photographs them.
/// journey [--size 1080x700] [page prefix…]
@main @MainActor struct Journey {
    static var window: NSWindow!
    static let output = URL(fileURLWithPath: ".build/journey", isDirectory: true)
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

    /// The display link sleeps with a locked screen, so the camera is brought to its goal by hand.
    static let locked = (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    static func wait(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
        if locked { w.stage.view?.rig?.settle() }
    }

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
    static func key(_ code: UInt16, _ text: String, pause: Double = 0.9) async {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            NSApp.postEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!, atStart: false)
        }
        await wait(pause)
    }
    static func escape() async { await key(53, "\u{1b}") }
    static func expect(_ name: String, _ good: Bool) { print(good ? "PASS" : "FAIL ERROR", name) }

    final class Reel: NSObject {
        var times = [Double](), each: () -> Void = {}
        @objc func tick(_ link: CADisplayLink) { times.append(CACurrentMediaTime()); each() }
    }

    /// What moves: the camera when the pointer runs over the menu, the needles when the ignition comes on.
    static func flow() async {
        let view = w.stage.view!, reel = Reel()
        let link = window.contentView!.displayLink(target: reel, selector: #selector(Reel.tick(_:)))
        link.add(to: .main, forMode: .common)
        w.path = []
        await wait(1.5)
        var eyes = [(SIMD3<Float>, Bool)]()
        reel.each = { eyes.append((view.pointOfView!.simdPosition, w.stage.twin.inside)) }
        reel.times = []
        for pace in [0.07, 0.26, 0.4] {
            for place in Place.main.map(\.place) + Place.main.map(\.place).reversed() { w.pointed = place; await wait(pace) }
        }
        await wait(1.2)
        reel.each = {}
        guard reel.times.count > 60 else { print("SKIP the screen is locked, nothing to time"); link.invalidate(); return }
        let gaps = zip(reel.times.dropFirst(), reel.times).map { ($0 - $1) * 1000 }.sorted()
        print(String(format: "Frames over the menu: median %.1f ms, 99 %% %.1f ms, worst %.1f ms (%d)", gaps[gaps.count / 2], gaps[gaps.count * 99 / 100], gaps.last!, gaps.count))
        // A change of direction shows as a jump in speed between two frames.
        var jolt: Float = 0
        for i in 4..<eyes.count - 2 where Set(eyes[i - 4...i + 2].map(\.1)).count == 1 {
            jolt = max(jolt, simd_length((eyes[i].0 - eyes[i - 1].0) - (eyes[i - 1].0 - eyes[i - 2].0)))
        }
        print(String(format: "Largest change of speed: %.0f mm a frame", jolt * 1000))
        for place in [Place.diagnostic, .program, .garage] { w.pointed = place; await wait(0.9); shoot("41-\(place)") }
        w.pointed = nil
        await wait(0.6)

        // Needles.
        w.stage.look(.gauges)
        w.stage.twin.ignition = false
        await wait(2.5)
        var pointers = [SCNNode]()
        view.scene!.rootNode.enumerateHierarchy { node, _ in if node.name == ClusterNeedle.name { pointers.append(node) } }
        expect("eight pointers, needle and shadow", pointers.count == 8)
        let shown = pointers.flatMap(\.childNodes).allSatisfy { $0.categoryBitMask == Fusion.Layer.part }
        expect("no needle is drawn among the still parts", shown)
        var turns = [[Double]]()
        reel.times = []
        reel.each = { turns.append(pointers.map { Double($0.presentation.eulerAngles.z) * 180 / .pi }) }
        w.stage.twin.ignition = true
        await wait(0.62)
        // A reading in the middle of the sweep.
        w.stage.needles = Sample(rpm: 900, speed: 0, coolant: 88)
        await wait(1.6)
        reel.each = {}
        link.invalidate()
        let range = (0..<8).map { slot in (turns.map { $0[slot] }.max() ?? 0) - (turns.map { $0[slot] }.min() ?? 0) }
        expect("the four needles sweep the scale, \(range.map { Int($0) })", range.allSatisfy { $0 > 60 })
        // The sweep peaks near 620 degrees a second.
        var fast = 0.0
        for i in 2..<turns.count {
            let span = max(0.016, reel.times[i] - reel.times[i - 1])
            for slot in 0..<8 { fast = max(fast, abs(turns[i][slot] - turns[i - 1][slot]) / span) }
        }
        expect(String(format: "no needle jumps, %.0f degrees a second at most", fast), fast < 1000)
        w.stage.needles = nil
        w.stage.twin.ignition = false
        await wait(1)
        w.stage.twin.ignition = true
        await wait(0.6)
        shoot("42-allumage")
        w.stage.look(.hero)
        await wait(0.16)
        shoot("43-fondu")
    }

    /// Positions are those of the 1360 × 860 window.
    static func hands() async {
        window.makeKeyAndOrderFront(nil)
        w.use(.demo)
        w.path = []
        await wait(1.8)
        let stage = w.stage
        func studio(_ view: NSView) -> StudioView? { (view as? StudioView) ?? view.subviews.lazy.compactMap(studio).first }
        let view = studio(window.contentView!)!
        // Look for the parts where the camera really shows them.
        func look() -> [String: CGPoint] {
            var spots = [String: CGPoint]()
            for x in stride(from: 480.0, to: 1300, by: 12) {
                for y in stride(from: 180.0, to: 700, by: 12) {
                    if let part = view.part(at: CGPoint(x: x, y: view.bounds.height - y)) { spots["\(part)"] = spots["\(part)"] ?? CGPoint(x: x + 4, y: y + 4) }
                }
            }
            return spots
        }
        let spots = look()
        print("Parts under the pointer:", spots.keys.sorted().joined(separator: ", "))
        if let door = spots["door(GolfCore.Door.fl)"] { await click(door.x, door.y); expect("a click opens the driver door", stage.twin[.fl] > 0); await wait(0.8); shoot("90-porte") }
        else { expect("driver door found", false) }
        if let lamp = look()["headlamp"] { await click(lamp.x, lamp.y); expect("a click lights the headlamps", stage.twin.beam == .parking) } else { expect("headlamp found", false) }
        let yaw = stage.shot.yaw
        mouse(.leftMouseDown, 900, 760)
        for step in 1...8 {
            let event = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: .zero, mouseButton: .left)!
            event.setIntegerValueField(.mouseEventDeltaX, value: 12)
            _ = step
            view.mouseDragged(with: NSEvent(cgEvent: event)!)
        }
        mouse(.leftMouseUp, 1000, 760)
        await wait(0.6)
        expect("dragging turns the car", abs(stage.shot.yaw - yaw) > 0.3 && stage.moved)
        await click(150, 245)
        print("path", w.path)
        expect("a click enters a menu", w.path.count == 1)
        let entered = w.path.count
        await escape()
        expect("Escape goes back", entered == 1 && w.path.isEmpty)
        // Menus with the arrow keys.
        for _ in 0..<(1 + Place.main.map(\.place).firstIndex(of: .garage)!) { await key(125, "\u{F701}", pause: 0.15) }
        expect("arrows choose a line", w.pointed == .garage)
        await key(36, "\r")
        expect("Return opens it", w.path == [.garage])
        await key(123, "\u{F702}")
        expect("the left arrow goes back", w.path.isEmpty)
        // The source leaves in the middle of a scan, then another one starts at once.
        w.path = [.diagnostic, .scan]
        w.startScan(all: true)
        await wait(0.7)
        w.use(.none)
        expect("a scan cut short leaves nothing behind", w.scan.isEmpty && !w.scanning)
        w.use(.demo)
        w.startScan(all: false)
        while w.scanning { await wait(0.1) }
        expect("the next scan is whole", w.scan.count == Module.common.count && w.report?.readings.count == Module.common.count)
        // Quick moves between groups keep the session.
        w.path = [.diagnostic, .units, .unit(.engine), .blocks(.engine)]
        await wait(1.5)
        for _ in 0..<4 { await click(200, 158); await wait(0.05) }
        expect("the session survives quick changes", w.unit != nil && w.unitError == nil)
        // Erasing leaves a report first.
        w.path = [.diagnostic, .units, .unit(.engine), .faults(.engine)]
        await wait(1.2)
        let reports = w.reports.count, faults = w.memory.count
        await w.clearFaults()
        expect("erasing keeps a report", faults > 0 && w.reports.count == reports + 2 && w.reports[1].faults.count == faults && w.reports[0].erased == true)
        w.path = []
        await wait(1)
        // A measure is marked, kept, then compared with the next one.
        w.path = [.analyses, .analysis("boost")]
        await wait(1.5)
        for pass in 0..<2 {
            await key(49, " ")
            await wait(2.5)
            await key(46, "m")
            await wait(1.2)
            await key(49, " ")
            shoot("95-mesure-\(pass)")
            if pass == 0 {
                await click(170, 818)
                expect("a measure is kept with its mark", w.captures.count == 1 && w.captures[0].marks.count == 1 && w.captures[0].points.count > 5)
            }
        }
        w.path = []
        await wait(0.8)
        // Search.
        w.finding = true
        await wait(0.5)
        for letter in "ceinture" { await key(0, String(letter), pause: 0.04) }
        await wait(0.4)
        shoot("93-chercher")
        await key(36, "\r")
        expect("search opens a setting", w.path == [.program, .comfort(.cluster)] && !w.finding)
        for (text, place) in [("17965", Place.diagnostic), ("p0101", .diagnostic), ("jantes", .garage), ("aileron xyz", .settings)] {
            let first = Find.search(text, in: Find.all(w), w).first
            print("search", text, first?.title ?? "nothing")
            if let first { first.run(w); expect("\(text) leads to \(place)", w.path.first == place) } else { expect("nothing for \(text)", text == "aileron xyz") }
            await wait(0.3)
        }
        shoot("94-code")
        var clock = Date.now
        let list = Find.all(w)
        print("search list ms", Int(Date.now.timeIntervalSince(clock) * 1_000), list.count)
        clock = .now
        for text in ["p", "pr", "pression", "pression turbo"] { _ = Find.search(text, in: list, w) }
        print("one search ms", Int(Date.now.timeIntervalSince(clock) * 250))
        // Picture of the car, checked in every frame.
        w.path = [.garage, .photo]
        await wait(2)
        shoot("95-photo")
        for aspect in [16.0 / 9, 0.8] {
            stage.frame(aspect)
            await wait(1.2)
            let start = CACurrentMediaTime()
            let picture = stage.shoot()
            print("picture", picture?.pixelsWide ?? 0, picture?.pixelsHigh ?? 0, String(format: "%.2f s", CACurrentMediaTime() - start))
            expect("a picture is drawn", picture != nil)
            try? picture?.representation(using: .png, properties: [:])?.write(to: output.appending(path: "photo-\(aspect > 1 ? "large" : "haute").png"))
        }
        w.path = []
        await wait(1)
        // A setting, from the switch to the control unit.
        w.path = [.program, .comfort(.comfort)]
        await wait(2)
        await click(420, 217)
        shoot("91-reglage")
        await click(240, 815)
        await wait(0.6)
        expect("the review sheet opens", window.attachedSheet != nil)
        if let sheet = window.attachedSheet {
            let main = window!
            window = sheet
            shoot("92-ecriture")
            let count = w.backups.count
            await click(sheet.frame.width - 130, sheet.frame.height - 45)
            await wait(1.2)
            window = main
            expect("writing makes a backup first", w.backups.count == count + 1)
            expect("nothing left to write", w.error == nil && window.attachedSheet == nil)
        }
        shoot("93-ecrit")
        // A label held on the car.
        w.path = [.diagnostic, .scan]
        await wait(1)
        w.startScan(all: false)
        await wait(0.5)
        while w.scanning { await wait(0.2) }
        await wait(1.5)
        if let pin = stage.pins.first, let point = stage.points[pin.id] {
            let origin = view.convert(CGPoint.zero, to: nil)
            print("pin", point, origin)
            if let door = (stride(from: 700.0, to: 1300, by: 12).lazy.flatMap { x in stride(from: 300.0, to: 600, by: 12).lazy.map { CGPoint(x: x, y: $0) } }
                .first { view.part(at: CGPoint(x: $0.x, y: view.bounds.height - $0.y)) == .door(.fl) }) {
                await click(door.x + 5, door.y + 5)
                expect("labels do not cover the car", stage.twin[.fl] > 0)
            }
            await click(point.x, point.y - 62)
            print("path", w.path)
            expect("a label opens its fault", w.path.count == 3)
        } else { expect("labels on the car", false) }
    }

    static func page(_ name: String, _ path: [Place], after: Double = 1.8, _ act: () async -> Void = {}) async {
        guard only.isEmpty || only.contains(where: name.hasPrefix) else { return }
        w.path = path
        await wait(after)
        await act()
        shoot(name)
    }

    /// A life of repairs, from a declared breakage to a closed fault.
    static func repairs() async {
        guard only.isEmpty || only.contains(where: { $0.hasPrefix("5") || $0.hasPrefix("6") }) else { return }
        await page("50-etat-vide", [.repairs, .state])
        await page("51-declarer", [.repairs, .declare(nil)])
        await page("51b-ou", [.repairs, .declare(nil)]) { await click(200, 492); for letter in "volant" { await key(0, String(letter), pause: 0.05) }; await wait(0.6) }
        var mirror = Repair(title: "Rétroviseur droit fendu", zone: .doorFrontRight, urgency: .watch), hose = Repair(title: "Durite d’échangeur percée", zone: .turbo, urgency: .stop)
        mirror.notes = "Choc de parking, le miroir tient encore."
        hose.steps = ["Déposer la protection sous moteur", "Contrôler les colliers"].map { Repair.Step($0) }
        hose.steps[0].done = true
        var order = Order(supplier: "Oscaro", number: "A-1042", expected: .now.addingTimeInterval(3 * 86_400), shipping: 7.9)
        order.tracking = "XY123"
        var pipe = Article(name: "Durite d’échangeur", reference: "1J0 145 838 T", price: 38.5, repair: hose.id), glass = Article(name: "Miroir droit", price: 14, repair: mirror.id)
        pipe.order = order.id
        glass.quantity = 1
        w.edit { $0.repairs += [mirror, hose]; $0.orders.append(order); $0.articles += [pipe, glass] }
        w.follow(.engine, Fault(17_965, 0xA3))
        let turbo = w.repairs.last!.id
        await page("52-etat", [.repairs, .state])
        await page("53-suivi", [.repairs, .worklist])
        await page("54-reparation", [.repairs, .worklist, .repair(hose.id)])
        await page("55-articles", [.repairs, .articles])
        await page("56-commande", [.repairs, .articles, .order(order.id)])
        await page("55b-ajouter", [.repairs, .articles]) { await click(150, 815); if let sheet = window.attachedSheet { let main = window!; window = sheet; shoot("55c-fiche-piece"); window = main; main.endSheet(sheet) } }
        await page("56b-nouvelle-commande", [.repairs, .articles, .order(nil)])
        await page("57-terminer", [.repairs, .worklist, .repair(hose.id), .finish(hose.id)])
        await w.finish(turbo, .init(labour: 45), fitting: [])
        await page("58-a-verifier", [.repairs, .worklist, .repair(turbo)])
        await page("59-accueil", [])
        // Followed values: a drooping air mass, then a new sensor.
        for (day, air) in [(-90.0, 860.0), (-60, 790), (-30, 700), (0.01, 905)] {
            let points = (0..<40).map { Capture.Point(id: $0, time: Double($0) / 2, values: [1_500 + Double($0) * 70, 900, air * (0.6 + Double($0) / 100), 42]) }
            w.keep(Capture(date: .now.addingTimeInterval(day * 86_400), analysis: "air", identity: "038906019", demo: true, units: ["tr/min", "mg/coup", "mg/coup", "%"], points: points, marks: []))
        }
        w.startCheckup()
        while w.checking { await wait(0.2) }
        await page("60-sante", [.repairs, .health], after: 1.5)
        // Nothing leaves a page while the memory is being erased, and the old fault does not count as a relapse.
        let here = w.path
        let erasing = Task { await w.clearCheckup() }
        while !w.busy { await wait(0.01) }
        w.path = []
        expect("a page stays while the car is written to", w.path == here && w.busy)
        await erasing.value
        expect("the old fault is not a relapse", w.book.repairs.first { $0.id == turbo }.map(w.book.stage) == .toCheck)
        await page("61-avant-apres", [.repairs, .worklist, .repair(turbo)])
        await page("62-disposition", [.settings, .layout])
        await page("62b-agents", [.settings, .agents])
        await page("63-raccourcis", [.settings, .shortcuts])
        await page("64-dossier", [.service, .dossier])
        let paper = Dossier(w: w, choice: DossierChoice(), trips: []).pdf()
        expect("the file of the car is printed", (paper?.count ?? 0) > 20_000)
        try? paper?.write(to: URL(filePath: ".build/journey/dossier.pdf"))
        w.preferences.hidden = ["\(Place.drive)"]
        w.preferences.order = ["\(Place.repairs)"]
        await page("65-accueil-regle", [])
        w.preferences = Preferences()
    }

    static func tuning() async {
        guard only.isEmpty || only.contains(where: { $0.hasPrefix("7") }) else { return }
        await page("70-cartographie", [.program, .tuning])
        guard let id = await w.maps.start(SyntheticImage.make(.ajm), name: "Projet d’essai"), let bench = w.maps.bench else { return expect("the practice project opens", false) }
        await page("71-projet", [.program, .tuning, .tune(id)])
        guard let smoke = bench.original.maps(in: bench.block).first(where: { $0.kind == .smokeLimiter }) ?? bench.original.maps(in: bench.block).first else { return }
        await page("72-carte", [.program, .tuning, .tune(id), .tuneMap(id, smoke.address)])
        let began = Date.now
        w.maps.edit { try $0.apply(.percent(4), to: smoke, CellRange(from: .init(row: 2, column: 2), to: .init(row: 6, column: 7)), allBlocks: true) }
        print("edit ms", Int(Date.now.timeIntervalSince(began) * 1_000))
        while w.maps.bench?.judged != true { await wait(0.02) }
        print("judged ms", Int(Date.now.timeIntervalSince(began) * 1_000))
        w.maps.focus = [.init(row: 2, column: 2), .init(row: 6, column: 7)]
        await page("73-carte-modifiee", [.program, .tuning, .tune(id)])
        w.maps.focus = [.init(row: 2, column: 2), .init(row: 6, column: 7)]
        await page("73-carte-modifiee", [.program, .tuning, .tune(id), .tuneMap(id, smoke.address)])
        await click(198, 263)
        await wait(0.8)
        shoot("74-surface")
        await click(303, 263)
        await wait(0.8)
        shoot("74-courbe")
        await page("75-controle", [.program, .tuning, .tune(id), .tuneReview(id)])
        expect("a version is kept", w.maps.save("Fumée adoucie", note: "Essai") && !w.maps.unsaved)
        await page("76-versions", [.program, .tuning, .tune(id), .tuneVersions(id)])
        await page("77-export", [.program, .tuning, .tune(id), .tuneExport(id)])
        do {
            let export = try await w.maps.export(accepting: true)
            expect("the export proves itself", export.verify(readBack: export.firmware.data).isSafe)
            let folder = Archive.root.deletingLastPathComponent().appending(path: "export-" + UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: folder) }
            try MapExport.write(export, original: bench.original, to: folder)
            expect("three files leave, the original intact", try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 3 && Data(contentsOf: folder.appending(path: "original.bin")) == bench.original.firmware.data)
            do { try MapExport.write(export, original: bench.original, to: folder); expect("nothing is replaced", false) } catch { expect("nothing is replaced", true) }
            // The app starts again: the draft and its version come back.
            w.maps.edit { try $0.apply(.add(1), to: smoke, CellRange(.init(row: 0, column: 0))) }
            let again = MapStore(car: Archive.directory)
            await again.open(id)
            expect("the work left on the table is found again", again.bench?.draft.changes == w.maps.bench?.draft.changes && again.unsaved && again.bench?.base == w.maps.bench?.base)
            let archive = WorkshopArchive(directory: Archive.directory), copy = Archive.root.deletingLastPathComponent().appending(path: "copie-" + UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: copy) }
            w.flush()
            let saved = try archive.export(to: copy, preferences: Data("{}".utf8), check: BackupContents.validate)
            expect("the maps are in the backup", saved.records.keys.contains { $0.hasPrefix("cartographie/") } && FileManager.default.fileExists(atPath: copy.path + "/donnees/cartographie/\(bench.original.sha256).bin"))
        } catch { print("export", error.localizedDescription) }
        // A file that is not the sample one: a second reading is asked for, and a damaged one refused.
        var foreign = SyntheticImage.make(.ajm)
        while let spot = foreign.range(of: Data("DEMO906019AJ".utf8)) { foreign.replaceSubrange(spot, with: Data("038906019AJ ".utf8)) }
        guard let real = await w.maps.start(foreign, name: "Lecture du 29", written: .distantPast) else { return expect("a foreign file opens", false) }
        await page("78-seconde-lecture", [.program, .tuning, .tune(real), .tuneExport(real)])
        var damaged = foreign
        damaged[0x200] ^= 1
        expect("a damaged second reading is refused", !w.maps.confirm(damaged, written: .now))
        w.maps.error = nil
        w.error = nil
        expect("two equal readings are accepted", w.maps.confirm(foreign, written: .now) && w.maps.project?.confirmed != nil)
    }

    static func tour() async {
        if only.contains("door") {
            for frame in 0..<14 { shoot(String(format: "00-porte-%02d", frame)); await wait(0.12) }
        }
        while w.stage.loading != .ready { await wait(0.1) }
        await wait(2.5)
        if only.isEmpty || only.contains("00") {
            for step in 0...5 { shoot("00-bienvenue-\(step)"); if step < 5 { await click(300, 733); await wait(1.2) } }
        }
        w.vehicle.engine = "AJM"
        w.welcome = false; w.stage.rest(); w.stage.look(.hero)
        if only.contains("hands") { await hands(); return }
        if only.contains("flow") { await flow(); return }
        await page("01-accueil", [])
        await page("01b-commandes", []) {
            w.stage.toggle(.lock)
            w.key = Control.wipers.rawValue
            await wait(0.8)
        }
        w.key = nil
        await page("02-accueil-survol", []) { w.preview = .analyses; await wait(1.5) }
        await page("02b-choix", []) { w.pointed = .repairs; await wait(1.5) }
        w.pointed = nil
        // All the way round, by day then by night.
        if only.contains("tour") {
            for night in [false, true] {
                w.stage.twin.night = night
                for step in 0..<8 { w.path = []; w.stage.look(.hero); w.stage.drag(CGSize(width: -Double(step) * .pi / 4 * 170, height: 0)); await wait(1.3); shoot("tour-\(night ? "nuit" : "jour")-\(step)") }
            }
            w.stage.twin.night = false
            return
        }
        await page("02-info", [.garage]) {
            Tips.shared.show(.init(title: Place.paint.title(w), text: Place.paint.why, facts: Place.paint.facts(w), frame: CGRect(x: 26, y: 150, width: 428, height: 64), beside: true))
            await wait(0.9)
        }
        for item in Place.main where item.place != .drive { await page("03-menu-\(item.place)", [item.place]) }
        await page("04-scan-sans-cable", [.diagnostic, .scan])
        w.use(.demo)
        await page("05-scan", [.diagnostic, .scan]) { w.startScan(all: false); await wait(1); while w.scanning { await wait(0.2) }; await wait(1.6) }
        await page("06-rapports", [.diagnostic, .reports])
        if let report = w.reports.first {
            await page("07-rapport", [.diagnostic, .reports, .report(report.id)])
            if let hit = report.faults.first { await page("08-defaut", [.diagnostic, .reports, .report(report.id), .fault(hit.module, hit.fault)]) }
        }
        await page("09-calculateurs", [.diagnostic, .units])
        await page("10-calculateur", [.diagnostic, .units, .unit(.engine)], after: 2.5)
        await page("11-defauts", [.diagnostic, .units, .unit(.engine), .faults(.engine)], after: 2.5)
        await page("12-mesures", [.diagnostic, .units, .unit(.engine), .blocks(.engine)], after: 3)
        await page("13-actionneurs", [.diagnostic, .units, .unit(.cluster), .outputs(.cluster)], after: 3)
        await page("13a-sortie", [.diagnostic, .controls, .outputs(.comfort)], after: 2) { expect("the wanted output is reached", (try? await w.reachOutput(1_131)) == true); await wait(0.5) }
        await page("13b-commandes", [.diagnostic, .controls])
        await page("14-fiche", [.diagnostic, .units, .unit(.cluster), .info(.cluster)], after: 2.5)
        await page("12b-mesures-nommees", [.diagnostic, .units, .unit(.engine), .blocks(.engine)], after: 1.5) { w.block = 3; await wait(1.5) }
        await page("14b-reglages", [.diagnostic, .units, .unit(.engine), .basics(.engine)], after: 2.5)
        await page("14c-reglage", [.diagnostic, .units, .unit(.engine), .basic(.engine, 3)], after: 2.5)
        await page("14d-code", [.diagnostic, .units, .unit(.engine), .access(.engine)], after: 2.5)
        await page("14e-code-accepte", [.diagnostic, .units, .unit(.engine), .access(.engine)], after: 2.5) { expect("a code is accepted", await w.login(11_463) == .accepted(coding: 2)) }
        await page("15-analyses", [.analyses])
        for analysis in w.analyses { await page("16-analyse-\(analysis.id)", [.analyses, .analysis(analysis.id)], after: 2.5) }
        await page("17-confort", [.program, .comfort(.comfort)], after: 3)
        await page("18-combine", [.program, .comfort(.cluster)], after: 3)
        await page("19-adaptation", [.program, .units, .unit(.comfort), .channels(.comfort)], after: 3)
        await page("20-codage", [.program, .units, .unit(.gateway), .coding(.gateway)], after: 3) {
            _ = await w.write([.coding(6)])
            await wait(0.6)
        }
        await page("21-sauvegardes", [.program, .backups])
        if let backup = w.backups.first { await page("22-sauvegarde", [.program, .backups, .backup(backup.id)], after: 2.5) }
        await page("23-rouler", [.drive])
        await page("24-instruments", [.drive, .live]) { w.startDrive(); await wait(8); w.drive.mark("Bruit") }
        if w.drive.recording { w.drive.stop(); await wait(2.5); shoot("25-trajet") }
        await page("26-trajets", [.drive, .trips])
        for place in [Place.paint, .wheels, .body, .cabin, .lights, .looks] { await page("27-\(place)", [.garage, place], after: 2.2) }
        await page("28-portes", [.garage, .lights]) { for door in Door.allCases { w.stage.twin[door] = door.limit }; await wait(1.5) }
        await page("29-eclate", [.garage, .parts]) { w.stage.assembly.amount = 1; await wait(1.8) }
        await page("30-optique", [.garage, .parts]) {
            w.stage.assembly.amount = 0.6; w.stage.assembly.solo = .optics; w.stage.assembly.optic = .leftHead
            w.stage.look(w.stage.assembly.shot); await wait(2)
        }
        await page("31-roue", [.garage, .parts]) {
            w.stage.assembly.amount = 0.6; w.stage.assembly.solo = .wheels; w.stage.assembly.corner = .fl
            w.stage.look(w.stage.assembly.shot); await wait(2)
        }
        await page("32-planche", [.garage, .parts]) {
            w.stage.assembly.amount = 0.6; w.stage.assembly.solo = .interior; w.stage.assembly.dashboard = .gauges
            w.stage.look(w.stage.assembly.shot); await wait(2)
        }
        await repairs()
        await tuning()
        await page("33-fiche", [.service, .record(nil, .oil)])
        await page("34-prevoir", [.service, .due])
        await page("35-compteur", [.service, .meter])
        for place in [Place.vehicle, .link, .data, .display] { await page("36-\(place)", [.settings, place]) }
        await page("37-nuit", []) { w.stage.twin.night = true; w.stage.twin.beam = .low; await wait(1.8) }
        w.stage.twin.night = false
    }
}
