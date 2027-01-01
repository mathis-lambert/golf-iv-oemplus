import Agent
import AppKit
import GolfCore
import SwiftUI

/// Runs the real golfiv command against the real window, on empty data and the demonstration car.
@main @MainActor struct AgentCheck {
    static let w = Workshop()
    static var window: NSWindow!
    static let folder = URL(filePath: ProcessInfo.processInfo.environment["GOLFIV_DATA"]!, directoryHint: .isDirectory)
    static var failures = 0, used = Set<String>()

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        window = NSWindow(contentRect: CGRect(x: 80, y: 80, width: 1360, height: 860), styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.contentViewController = NSHostingController(rootView: Shell(w: w).preferredColorScheme(.light).tint(Theme.indigo).environment(\.locale, fr))
        window.setContentSize(CGSize(width: 1360, height: 860))
        window.orderFront(nil)
        Task {
            w.desk.open()
            await tour()
            w.desk.close()
            print(failures == 0 ? "PASS every step" : "FAIL ERROR \(failures) steps")
            exit(failures == 0 ? 0 : 1)
        }
        app.run()
    }

    static func expect(_ name: String, _ good: Bool, _ detail: String = "") {
        if !good { failures += 1 }
        print(good ? "PASS" : "FAIL ERROR", name, good ? "" : detail)
    }
    struct Answer { let exit: Int32, json: Any?, text: String
        subscript(_ path: String...) -> String {
            var value = json
            for step in path { value = Int(step).flatMap { index in (value as? [Any]).flatMap { $0.indices.contains(index) ? $0[index] : nil } } ?? (value as? [String: Any])?[step] }
            return value.map { "\($0)" } ?? ""
        }
        var count: Int { (json as? [Any])?.count ?? -1 }
    }
    static func launch(_ words: [String], input: String? = nil) -> (Process, Pipe, Pipe) {
        if let command = Parser.command(words)?.0 { used.insert(command.name) }
        let task = Process(), out = Pipe(), wrong = Pipe(), entry = Pipe()
        task.executableURL = URL(filePath: ".build/debug/golfiv")
        task.arguments = words
        task.standardOutput = out
        task.standardError = wrong
        task.standardInput = entry
        try! task.run()
        if let input { entry.fileHandleForWriting.write(Data(input.utf8)) }
        try? entry.fileHandleForWriting.close()
        return (task, out, wrong)
    }
    /// The window goes on living while the command waits.
    static func run(_ words: String..., input: String? = nil) async -> Answer {
        let (task, out, wrong) = launch(words, input: input)
        let data = await Task.detached { (out.fileHandleForReading.readDataToEndOfFile(), wrong.fileHandleForReading.readDataToEndOfFile()) }.value
        task.waitUntilExit()
        let text = task.terminationStatus == 0 ? data.0 : data.1
        return Answer(exit: task.terminationStatus, json: try? JSONSerialization.jsonObject(with: text, options: .fragmentsAllowed), text: String(decoding: text.prefix(600), as: UTF8.self))
    }
    static func good(_ name: String, _ answer: Answer, _ test: Bool = true) { expect(name, answer.exit == 0 && answer.json != nil && test, "exit \(answer.exit) \(answer.text)") }
    static func bad(_ name: String, _ answer: Answer, _ kind: Refusal.Kind) { expect(name, answer.exit == kind.exit && !answer["error", "message"].isEmpty, "exit \(answer.exit) \(answer.text)") }

    static func tour() async {
        while w.stage.loading != .ready { try? await Task.sleep(for: .milliseconds(100)) }
        bad("the first questions come first", await run("open", "scan"), .busy)
        w.vehicle.engine = "AJM"
        w.welcome = false
        var a = await run("status")
        good("status", a, a["car", "engine"] == "AJM" && a["page"] == "Accueil" && a["connector", "source"] == "none")
        bad("no connector, no scan", await run("scan"), .car)

        // Repairs and parts, from the breakage to the service book.
        good("zones", await run("zone", "search", "colonne", "de", "direction"))
        a = await run("repair", "add", "--json", "-", input: #"{"title":"Colonne de direction","urgency":"soon","notes":"Le « point dur »\nà gauche"}"#)
        good("a repair is declared", a, a["zone"] == "steering" && a["notes"].contains("\n"))
        let repair = a["id"]
        a = await run("part", "add", "--name", "Colonne", "--repair", repair, "--price", "89,90", "--link", "exemple.fr/colonne", "--stage", "ordered", "--supplier", "Ovoko", "--number", "42", "--shipping", "21.08", "--tracking", "6A12345678901")
        good("a part already ordered", a, a["stage"] == "ordered" && a["link"] == "https://exemple.fr/colonne" && !a["order"].isEmpty)
        let column = a["id"], order = a["order"]
        a = await run("order", "list")
        good("its order", a, a.count == 1 && a["0", "id"] == order && a["0", "total"] == "110.98" && a["0", "trackingPage"].hasPrefix("https://"))
        good("an order is corrected", await run("order", "edit", order, "--expected", "2027-01-05", "--number", ""), w.orders[0].number.isEmpty && w.orders[0].tracking == "6A12345678901")
        bad("two ways to order", await run("part", "add", "--name", "x", "--order", order, "--supplier", "y"), .usage)
        bad("order fields need an order", await run("part", "edit", column, "--supplier", "y"), .usage)
        let screw = await run("part", "add", "--name", "Vis"), clip = await run("part", "add", "--name", "Agrafe")
        good("a part to order", screw, screw["stage"] == "to-order")
        a = await run("order", "add", "--part", screw["id"], "--part", clip["id"], "--supplier", "Oscaro")
        good("two parts in one order", a, (a.json as? [String: Any]).flatMap { $0["parts"] as? [Any] }?.count == 2)
        good("an order is cancelled", await run("order", "cancel", a["id"]), w.orders.count == 1 && w.articles(.toOrder).count == 2)
        good("a part changes state", await run("part", "edit", screw["id"], "--stage", "received", "--quantity", "4"), w.articles(.received).first?.quantity == 4)
        good("a part leaves", await run("part", "remove", clip["id"]), w.stock.count == 2)
        good("the parcel is there", await run("order", "receive", order), w.articles(.ordered).isEmpty)
        good("parts of a repair", await run("part", "list", "--repair", repair, "--stage", "received"))
        good("a step", await run("repair", "step", repair, "Débrancher la batterie"))
        a = await run("repair", "step", repair, "1", "--done", "on")
        good("a step is done", a, a["steps", "0", "done"] == "1")
        good("a day is planned", await run("repair", "edit", repair, "--planned", "2027-01-09", "--notes", ""), w.repairs[0].notes.isEmpty && w.repairs[0].planned != nil)
        good("the page follows", await run("open", "repair", repair), w.path.count == 3)
        a = await run("repair", "finish", repair, "--km", "214500", "--labour", "0")
        good("a repair is finished", a, a["done", "km"] == "214500" && a["parts", "0", "stage"] == "fitted" && w.service.log.history.count == 1)
        bad("twice is once too many", await run("repair", "finish", repair), .failed)
        a = await run("repair", "reopen", repair)
        good("a repair is reopened", a, a["done"].isEmpty && w.service.log.history.isEmpty)
        good("a repair is listed", await run("repair", "list", "--all"))
        good("a repair is shown", await run("repair", "show", String(repair.prefix(4))))
        good("a repair leaves", await run("repair", "remove", repair), w.repairs.isEmpty && w.path == [.repairs])
        bad("nothing under this name", await run("repair", "show", "zzzzzz"), .missing)

        good("service add", await run("service", "add", "--title", "Vidange", "--kind", "engine", "--km", "214000", "--date", "2026-12-01", "--cost", "62.40", "--next-km", "229000"))
        good("service meter", await run("service", "meter", "214600"))
        bad("a meter never goes back", await run("service", "meter", "100"), .failed)
        good("service list", await run("service", "list"))
        a = await run("service", "due")
        good("service due", a, a["0", "kmLeft"] == "14400")
        bad("tomorrow is not done", await run("service", "add", "--title", "x", "--date", "2140-01-01"), .usage)

        // The 3D car.
        good("lock", await run("control", "lock", "on"))
        try? await Task.sleep(for: .seconds(1.2))
        expect("the 3D car is locked", w.stage.twin.locked && !w.stage.twin.confirmation)
        for name in Command.controls { good("control \(name)", await run("control", name, "on")); _ = await run("control", name, "off") }
        good("view", await run("view", "--camera", "rear", "--night", "on"), w.stage.twin.night)
        _ = await run("view", "--night", "off", "--camera", "hero")
        for page in Command.pages where !["repair", "order", "report", "trip", "declare"].contains(page) { let a = await run("open", page); if a.exit != 0 { good("open \(page)", a) } }
        good("a form is opened", await run("open", "declare"))
        bad("what the owner types is not thrown away", await run("open", "home"), .busy)
        w.path = []
        try? await Task.sleep(for: .seconds(1.5))
        let picture = folder.appending(path: "golf.png").path
        good("photo", await run("photo", picture), FileManager.default.fileExists(atPath: picture))
        bad("a file is not replaced", await run("photo", picture), .failed)
        good("dossier", await run("dossier", folder.appending(path: "golf.pdf").path))
        good("cars", await run("car", "list"))
        good("car set", await run("car", "set", "--paint", w.garage.current.finish.id, "--name", "Ma Golf"))
        good("car show", await run("car", "show"))
        good("car select", await run("car", "select", short(w.fleet.active)))

        // The practice car, through the same links as the real one.
        good("demo", await run("connector", "use", "demo"), w.demo)
        good("connector test", await run("connector", "test"))
        good("connector list", await run("connector", "list"))
        a = await run("scan")
        good("scan", a, (a.json as? [String: Any]).flatMap { $0["readings"] as? [Any] }?.count == Module.common.count)
        good("report", await run("report", "show", a["id"]))
        good("reports", await run("report", "list", "--limit", "5"))
        a = await run("state")
        good("state", a)
        a = await run("unit", "faults", "engine")
        good("faults", a)
        let code = a["faults", "0", "code"]
        a = await run("code", code)
        good("a code is explained", a, !a["meaning"].isEmpty)
        good("a fault is followed", await run("repair", "follow", "engine", code), w.repairs.count == 1)
        bad("followed once", await run("repair", "follow", "engine", code), .failed)
        good("units", await run("unit", "list"))
        good("unit", await run("unit", "show", "17"))
        bad("airbags stay out", await run("unit", "show", "airbags"), .missing)
        bad("airbags stay out by address", await run("unit", "faults", "15"), .missing)
        a = await run("unit", "measure", "engine", "3", "11", "--samples", "3")
        good("measures", a, (a.json as? [String: Any]).flatMap { $0["samples"] as? [Any] }?.count == 3)
        good("outputs unknown", await run("output", "list", "comfort"))
        a = await run("output", "run", "comfort", "1223")
        good("unlock through the control unit", a, a["code"] == "1223" && w.knownOutputs(of: .comfort) == [1458, 1223])
        try? await Task.sleep(for: .seconds(1.4))
        expect("the 3D car follows", !w.stage.twin.locked)
        a = await run("output", "stop")
        good("output stop", a, a["stopped"] == "1" && w.test == nil)
        good("next output", await run("output", "run", "cluster"))
        bad("an output nobody has", await run("output", "run", "cluster", "9"), .missing)
        expect("nothing is left running", w.test == nil)
        good("clear", await run("unit", "clear", "comfort"))
        good("checkup", await run("checkup"))
        good("checkup clear", await run("checkup", "clear"))
        good("health", await run("health"))
        w.path = [.drive]
        w.startDrive()
        try? await Task.sleep(for: .seconds(3))
        bad("a drive is not disturbed", await run("scan"), .busy)
        w.drive.stop()
        while w.drive.busy { try? await Task.sleep(for: .milliseconds(100)) }
        a = await run("trip", "list")
        good("trips", a, a.count == 1)
        good("trip", await run("trip", "show", a["0", "id"]))

        // Two commands at once: one works, the other is told.
        w.path = []
        let (first, out, _) = launch(["scan", "--all"])
        try? await Task.sleep(for: .milliseconds(600))
        bad("one voice at a time", await run("checkup"), .busy)
        good("reading goes on meanwhile", await run("status"))
        first.terminate()
        _ = await Task.detached { out.fileHandleForReading.readDataToEndOfFile() }.value
        try? await Task.sleep(for: .seconds(1.5))
        expect("a caller that leaves stops its scan", !w.scanning)

        // The owner's leave, asked for in the window.
        good("back to no connector", await run("connector", "use", "none"))
        for (name, answer) in [("accepted", true), ("refused", false)] {
            let asked = Task { do { try await w.desk.approve("Actionner ?", "Essai"); return true } catch { return false } }
            while w.desk.approval == nil { try? await Task.sleep(for: .milliseconds(50)) }
            try? await Task.sleep(for: .milliseconds(700))
            if answer { expect("the question is on screen", window.attachedSheet != nil) }
            bad("nothing moves under a question", await run("open", "home"), .busy)
            w.desk.answer(w.desk.approval!, answer)
            expect(name, await asked.value == answer && w.desk.approval == nil)
            try? await Task.sleep(for: .milliseconds(700))
        }
        let left = Task { do { try await w.desk.approve("Actionner ?", "Essai"); return true } catch { return false } }
        while w.desk.approval == nil { try? await Task.sleep(for: .milliseconds(50)) }
        left.cancel()
        expect("a question nobody waits for goes away", await !left.value && w.desk.approval == nil)
        try? await Task.sleep(for: .milliseconds(700))

        good("log", await run("log"))
        w.preferences.agents = false
        bad("agents not allowed", await run("status"), .refused)
        w.preferences.agents = true
        let missing = Set(Command.all.map(\.name)).subtracting(used)
        expect("every command was tried", missing.isEmpty, missing.sorted().joined(separator: ", "))

        // The link in the path of the shell never takes a place that is not its own.
        let app = folder.appending(path: "Golf.app"), link = folder.appending(path: "bin/golfiv"), files = FileManager.default
        try? files.createDirectory(at: app.appending(path: "Contents/Helpers"), withIntermediateDirectories: true)
        expect("no tool, no link", TerminalCommand.install(from: app, to: link) == .absent)
        try? files.copyItem(atPath: "/usr/bin/true", toPath: app.path + "/Contents/Helpers/golfiv")
        expect("the link is made", TerminalCommand.install(from: app, to: link) == .ready && (try? files.destinationOfSymbolicLink(atPath: link.path)) == app.path + "/Contents/Helpers/golfiv")
        let moved = folder.appending(path: "Golf 2.app")
        try? files.moveItem(at: app, to: moved)
        expect("the link follows the app", TerminalCommand.install(from: moved, to: link) == .ready && (try? files.destinationOfSymbolicLink(atPath: link.path)) == moved.path + "/Contents/Helpers/golfiv")
        try? files.removeItem(at: link)
        try? Data("mine".utf8).write(to: link)
        expect("a foreign file stays", TerminalCommand.install(from: moved, to: link) == .taken && (try? Data(contentsOf: link)) == Data("mine".utf8))
    }
}
