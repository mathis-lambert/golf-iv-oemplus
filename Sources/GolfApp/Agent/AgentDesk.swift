import Agent
import AppKit
import GolfCore
import SwiftUI

/// One command received, for the page that shows them.
struct AgentEntry: Identifiable {
    let id = UUID()
    let date = Date.now
    let command: String
    /// Nil when it went well.
    let refusal: String?
}
/// An action on the car, waiting for its owner.
struct Approval: Identifiable {
    let id = UUID()
    let title: String
    let detail: String
    fileprivate let answer: AsyncStream<Bool>.Continuation
}

/// Answers the command line. Everything goes through the workshop, with the rules that hold for the pages.
@Observable @MainActor final class AgentDesk {
    @ObservationIgnored unowned let w: Workshop
    @ObservationIgnored private var listener: Listener?
    private(set) var listening = false
    private(set) var log = [AgentEntry]()
    private(set) var approval: Approval?
    /// Brings the window back when the owner closed it.
    @ObservationIgnored var reopen: (() -> Void)?
    /// Command that talks to the car or moves through the pages. One at a time.
    @ObservationIgnored private var turn: String?

    init(_ w: Workshop) { self.w = w }

    func open() {
        guard listener == nil else { return }
        listener = Listener { [weak self] request in await self?.receive(request) ?? .failure(Refusal(.unreachable, "Golf IV se ferme.")) }
        listening = listener != nil
    }
    func close() {
        listener?.stop()
        listener = nil
        listening = false
    }

    func receive(_ request: Request) async -> Result<JSON, Refusal> {
        let result: Result<JSON, Refusal>
        do {
            guard let command = Command.all.first(where: { $0.name == request.command }) else {
                throw Refusal(.usage, "« \(request.command) » est inconnue de cette version de l’app.", hint: "golfiv commands")
            }
            guard w.preferences.agents else { throw Refusal(.refused, "Le propriétaire n’autorise pas les agents.", hint: "Réglages, Agents et terminal.") }
            // Stopping an output never waits.
            let alone = [.listen, .act].contains(command.effect) && command.name != "output stop" || ["open", "car select", "repair follow", "repair finish"].contains(command.name)
            if alone {
                if let turn { throw Refusal(.busy, "« \(turn) » est en cours.", hint: "Attends sa fin.") }
                turn = command.name
            }
            defer { if alone { turn = nil } }
            result = .success(try await run(command.name, Arguments(request.arguments, for: command)))
        } catch let refusal as Refusal { result = .failure(refusal) } catch let error as LinkError { result = .failure(Refusal(.car, error.localizedDescription)) } catch is Elsewhere {
            result = .failure(Refusal(.busy, "Le propriétaire a changé de page pendant la commande."))
        } catch is CancellationError {
            result = .failure(Refusal(.failed, "Commande interrompue."))
        } catch { result = .failure(Refusal(.failed, error.localizedDescription)) }
        if request.command != "log" {
            log.insert(AgentEntry(command: request.command, refusal: { if case .failure(let refusal) = result { refusal.message } else { nil } }()), at: 0)
            log.removeLast(max(0, log.count - 50))
        }
        return result
    }

    private func run(_ name: String, _ a: Arguments) async throws -> JSON {
        switch name.split(separator: " ")[0] {
        case "zone", "repair", "part", "order", "service": try await records(name, a)
        case "connector", "scan", "checkup", "report", "code", "state", "health", "unit", "output", "trip": try await diagnosis(name, a)
        default: try await app(name, a)
        }
    }

    // MARK: What the owner is doing comes first

    /// A page change would throw away what the owner is typing.
    func navigable() throws {
        guard !w.welcome else { throw Refusal(.busy, "L’app attend les premières réponses de son propriétaire.") }
        let writing = switch w.place { case .declare, .order(nil), .finish, .record, .coding, .channels, .access, .basic, .tuneMap, .tuneExport, .connect: true; default: false }
        guard !writing, !w.finding, w.error == nil, w.stranger == nil, approval == nil, !NSApp.windows.contains(where: { $0.attachedSheet != nil }) else {
            throw Refusal(.busy, "Le propriétaire remplit un formulaire ou répond à une question dans l’app.", hint: "Demande-lui de terminer, puis réessaie.")
        }
        try free()
    }
    /// The line to the car serves one question at a time.
    func free() throws {
        guard !w.busy, !w.scanning, !w.checking, !w.restoring, !w.drive.busy, !w.drive.recording, w.linkState != .checking else {
            throw Refusal(.busy, "L’app parle à la voiture, enregistre un trajet ou travaille sur ses fichiers.")
        }
    }
    /// The practice car needs no leave. The real one never moves without a click of its owner.
    func approve(_ title: String, _ detail: String) async throws {
        guard !w.demo else { return }
        guard approval == nil else { throw Refusal(.busy, "Une autre demande attend déjà le propriétaire.") }
        let (stream, answer) = AsyncStream.makeStream(of: Bool.self)
        approval = Approval(title: title, detail: detail, answer: answer)
        if !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) { reopen?() }
        NSApp.requestUserAttention(.informationalRequest)
        let limit = Task { try? await Task.sleep(for: .seconds(120)); answer.finish() }
        defer { limit.cancel(); approval = nil }
        // Ends with nothing when the caller leaves or when the time is over.
        var accepted: Bool?
        for await answer in stream { accepted = answer }
        try Task.checkCancellation()
        guard accepted == true else { throw Refusal(.refused, accepted == nil ? "Le propriétaire n’a pas répondu." : "Le propriétaire a refusé.", hint: "Ne redemande pas sans son accord.") }
    }
    func answer(_ approval: Approval, _ accepted: Bool) { approval.answer.yield(accepted); approval.answer.finish() }

    /// The workshop explains its refusals in an alert. Here they go to the caller.
    func reason() -> String {
        defer { w.error = nil }
        return w.error ?? "L’app n’a pas pu le faire."
    }
    func edit(_ change: (inout RepairBook) -> Void) throws { guard w.edit(change) else { throw Refusal(.failed, reason()) } }

    // MARK: Names

    /// A short beginning is enough while it is the only one.
    func find<T: Identifiable>(_ text: String?, in list: [T], _ what: String, _ help: String) throws -> T where T.ID == UUID {
        let text = (text ?? "").lowercased(), found = text.count < 3 ? [] : list.filter { $0.id.uuidString.lowercased().hasPrefix(text) }
        guard found.count < 2 else { throw Refusal(.missing, "« \(text) » désigne plusieurs éléments. Donne plus de caractères.") }
        guard let item = found.first else { throw Refusal(.missing, "\(what) « \(text) » introuvable.", hint: "golfiv \(help)") }
        return item
    }
    /// Writes a file asked by name, never over another one by accident.
    func write(_ data: Data?, _ a: Arguments, _ kind: String) throws -> JSON {
        let file = URL(filePath: a.text("file")!)
        guard file.pathExtension.lowercased() == kind else { throw Refusal(.usage, "Le nom du fichier doit finir par .\(kind).") }
        guard a.on("force") == true || !FileManager.default.fileExists(atPath: file.path) else { throw Refusal(.failed, "Ce fichier existe déjà.", hint: "Choisis un autre nom ou ajoute --force.") }
        guard let data else { throw Refusal(.failed, "L’image de la voiture n’est pas prête. Garde la fenêtre de l’app ouverte.") }
        try data.write(to: file, options: .atomic)
        return ["file": .string(file.path), "bytes": .whole(data.count)]
    }

    // MARK: The app, the 3D car and the cars

    private func app(_ name: String, _ a: Arguments) async throws -> JSON {
        switch name {
        case "status": return status
        case "log": return .array(log.map { ["date": .string($0.date.ISO8601Format()), "command": .string($0.command), "error": .text($0.refusal)] })
        case "open":
            try navigable()
            let page = a.text("page")!
            w.path = try path(page, a.text("id"))
            guard w.path.last?.needs == nil || w.source != .none else { return ["page": .string(page), "note": "Aucun connecteur : la page l’explique au propriétaire."] }
            return ["page": .string(page)]
        case "view":
            if let camera = a.text("camera") {
                let shots: [String: Shot] = ["hero": .hero, "rear": .rear, "profile": .profile, "nose": .nose, "wheel": .wheel, "above": .above, "driver": .driver, "gauges": .gauges, "dashboard": .dashboard, "console": .console]
                w.stage.look(shots[camera]!)
            }
            if let night = a.on("night"), night != w.stage.twin.night { w.stage.toggleNight() }
            if let ignition = a.on("ignition") { w.stage.twin.ignition = ignition }
            return ["night": .bool(w.stage.twin.night), "inside": .bool(w.stage.twin.inside), "ignition": .bool(w.stage.twin.ignition)]
        case "control":
            let control = Control(rawValue: a.text("name")!)!
            w.stage.set(control, a.on("state")!)
            return ["control": .string(control.rawValue), "on": .bool(a.on("state")!), "target": "voiture 3D"]
        case "photo":
            let picture = w.stage.portrait()?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))
            return try write(picture?.representation(using: .png, properties: [:]), a, "png")
        case "car show": return car
        case "car list":
            return .array(w.fleet.cars.map { ["id": .string(short($0.id)), "name": .string($0.name), "summary": .text($0.summary), "open": $0.id == w.fleet.active ? true : .null] })
        case "car select":
            let card = try find(a.text("id"), in: w.fleet.cars, "Voiture", "car list")
            try navigable()
            w.select(card)
            guard w.fleet.active == card.id else { throw Refusal(.failed, reason()) }
            w.path = []
            return car
        case "car set":
            let engine = a.text("engine")?.uppercased(), paint = a.text("paint")
            if let engine, !Engine.range.contains(where: { $0.code == engine }) { throw Refusal(.missing, "Moteur « \(engine) » inconnu. Connus : " + Engine.range.map(\.code).joined(separator: ", ") + ".") }
            if let paint, !Finish.range.contains(where: { $0.id == paint }) { throw Refusal(.missing, "Teinte « \(paint) » inconnue. Connues : " + Finish.range.map { "\($0.id) \($0.name)" }.joined(separator: ", ") + ".") }
            if let text = a.text("name") { w.vehicle.name = text }
            if let engine { w.vehicle.engine = engine }
            if let paint { w.garage.current.color = paint }
            return car
        case "dossier":
            var choice = DossierChoice()
            choice.costs = a.on("costs") ?? false
            choice.notes = a.on("notes") ?? false
            choice.serial = a.on("serial") ?? false
            let trips = await w.recentTrips()
            return try write(Dossier(w: w, choice: choice, trips: trips).pdf(), a, "pdf")
        default: throw Refusal(.usage, "« \(name) » n’est pas branchée.")
        }
    }

    private var status: JSON {
        let open = w.repairs.filter { w.book.stage($0).open }, last = w.reports.first { ($0.mode == .simulation) == w.demo }
        return [
            "app": .text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String), "car": car, "connector": connector,
            "page": .string(w.path.map { $0.title(w) }.joined(separator: " > ").nonempty ?? "Accueil"),
            "state": ["issues": .whole(w.state.items.count), "worst": .text(w.state.worst.map(urgency))],
            "repairs": ["open": .whole(open.count), "returned": count(open.filter { w.book.stage($0) == .returned }.count)],
            "parts": ["toOrder": .whole(w.articles(.toOrder).count), "ordered": .whole(w.articles(.ordered).count), "onShelf": .whole(w.articles(.received).filter { $0.repair == nil }.count)],
            "lastReading": last.map { ["id": .string(short($0.id)), "date": .string(Arguments.day($0.date)), "faults": .whole($0.faults.count)] } ?? .null,
            "nextService": w.service.nextReminder.map { ["title": .string($0.title), "due": .string($0.summary)] } ?? .null,
        ]
    }
    private func count(_ value: Int) -> JSON { value > 0 ? .whole(value) : .null }
    private var car: JSON {
        ["id": .string(short(w.fleet.active)), "name": .string(w.vehicle.name), "engine": .text(w.vehicle.engine), "motor": .text(w.vehicle.motor.map { "\($0.title) \($0.power) ch" }), "year": .whole(w.garage.current.year),
         "gearbox": .string(w.vehicle.gearbox.rawValue), "paint": .string("\(w.garage.current.finish.id) \(w.garage.current.finish.name)"), "km": .whole(w.service.log.latest?.km), "kmDate": .text(w.service.log.latest.map { Arguments.day($0.date) })]
    }

    private func path(_ page: String, _ id: String?) throws -> [Place] {
        let menu: [String: [Place]] = [
            "home": [], "diagnostic": [.diagnostic], "scan": [.diagnostic, .scan], "checkup": [.diagnostic, .checkup], "controls": [.diagnostic, .controls], "units": [.diagnostic, .units], "reports": [.diagnostic, .reports],
            "repairs": [.repairs], "state": [.repairs, .state], "health": [.repairs, .health], "worklist": [.repairs, .worklist], "declare": [.repairs, .declare(nil)], "parts": [.repairs, .articles],
            "analyses": [.analyses], "program": [.program], "comfort": [.program, .comfort(.comfort)], "cluster": [.program, .comfort(.cluster)], "backups": [.program, .backups], "tuning": [.program, .tuning],
            "drive": [.drive], "live": [.drive, .live], "trips": [.drive, .trips], "garage": [.garage], "paint": [.garage, .paint], "wheels": [.garage, .wheels], "body": [.garage, .body], "cabin": [.garage, .cabin],
            "lights": [.garage, .lights], "explode": [.garage, .parts], "looks": [.garage, .looks], "photo": [.garage, .photo], "service": [.service], "due": [.service, .due], "log": [.service, .log], "dossier": [.service, .dossier],
            "settings": [.settings], "vehicle": [.settings, .vehicle], "cars": [.settings, .cars], "connector": [.settings, .link], "data": [.settings, .data], "agents": [.settings, .agents],
        ]
        switch page {
        case "repair": return [.repairs, .worklist, .repair(try find(id, in: w.repairs, "Réparation", "repair list").id)]
        case "order": return [.repairs, .articles, .order(try find(id, in: w.orders, "Commande", "order list --all").id)]
        case "report": return [.diagnostic, .reports, .report(try find(id, in: w.reports, "Rapport", "report list").id)]
        case "trip": return [.drive, .trips, .trip(try find(id, in: w.drive.headers, "Trajet", "trip list").id)]
        default:
            guard let place = menu[page] else { throw Refusal(.usage, "Page « \(page) » inconnue.") }
            return place
        }
    }
}

/// Enough to tell a few thousand records apart, and cheap to repeat.
func short(_ id: UUID) -> String { String(id.uuidString.prefix(8)).lowercased() }
func urgency(_ value: Urgency) -> String { Command.urgencies[value.rawValue] }
