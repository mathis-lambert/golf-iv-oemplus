import GolfCore
import Connectors
import SwiftUI

/// Where the answers come from.
enum Source: Equatable {
    case demo, connector(Connector), none
}

/// What is known of the connector itself, before any question to the car.
enum LinkState: Equatable {
    case idle, checking, ready(name: String, volts: Double?), failed(String)
}

enum ScanState: Equatable { case waiting, reading, clean, faulty(Int), unread, absent, failed(String) }

@Observable @MainActor
final class Workshop {
    // MARK: Navigation
    var path: [Place] = [] {
        didSet {
            guard path != oldValue, !staying else { return }
            // Leaving would close the session in the middle of a write.
            if busy {
                staying = true
                path = oldValue
                staying = false
                say("Attends la fin de l’opération en cours")
            } else { travel(from: oldValue) }
        }
    }
    @ObservationIgnored private var staying = false
    var place: Place? { path.last }
    /// Line of a menu under the pointer or chosen with the arrow keys. The car shows it.
    var pointed: Place? { didSet { preview = pointed } }
    /// Round button under the pointer.
    var key: String?
    var finding = false
    /// Group of measurements chosen in the search.
    var block: Int?
    @ObservationIgnored let keys = Keys()
    /// Lets a hovered line show its part of the car.
    var preview: Place? {
        didSet {
            guard preview != oldValue, preferences.glance else { return }
            // The camera leaves once the pointer has settled, not for each line crossed.
            glance?.cancel()
            glance = Task {
                try? await Task.sleep(for: .seconds(preview == nil ? 0.35 : 0.2))
                if !Task.isCancelled { stage.look((preview ?? place)?.shot ?? .hero) }
            }
        }
    }
    @ObservationIgnored private var glance: Task<Void, Never>?
    private(set) var forward = true
    let stage = StageModel()
    /// Answers the command line.
    @ObservationIgnored private(set) lazy var desk = AgentDesk(self)

    // MARK: Arrangement
    var preferences: Preferences { didSet { if preferences != oldValue { try? Archive.store(preferences, "preferences", in: Archive.root) } } }

    // MARK: Records
    var garage: GarageData { didSet { storeGarage() } }
    var vehicle: Vehicle { didSet { store(vehicle, "profil"); card() } }
    private(set) var reports: [Report]
    private(set) var backups: [UnitBackup]
    private(set) var book: RepairBook
    /// What the book and the reports say together.
    private(set) var state = CarState(book: RepairBook(), memories: [], demo: false)
    private(set) var drive: DriveStore
    private(set) var service: ServiceStore
    private(set) var fleet: Fleet
    /// Engine maps of this car.
    private(set) var maps: MapStore
    var welcome: Bool
    var restoring = false
    var error: String?
    var toast: Event?

    // MARK: Link
    private(set) var source = Source.none
    /// KKL cables plugged in now.
    private(set) var ports: [String] = []
    private(set) var links: LinkBook
    private(set) var linkState = LinkState.idle
    private let car = DemoCar()
    @ObservationIgnored private var link: (any CarLink)?
    private(set) var unit: UnitInfo?
    private(set) var opening: Module?
    private(set) var unitError: String?
    private(set) var busy = false {
        // A cable pulled out during a write is let go once the write has ended.
        didSet { if oldValue, !busy { Task { settleLink() } } }
    }
    @ObservationIgnored private var session: Task<Void, Never>?

    // MARK: Outputs
    var test: OutputTest?
    /// Output wanted by the page that opened the test.
    var aim: Int?
    /// Learned on the practice car, forgotten with it.
    var practice = [String: KnownOutputs]()
    /// Ends an output nobody stopped.
    @ObservationIgnored var watchdog: Task<Void, Never>?

    // MARK: Scan
    private(set) var scan: [(module: Module, state: ScanState)] = []
    private(set) var scanning = false
    private(set) var report: Report?
    @ObservationIgnored private var scanner: Task<Void, Never>?
    var demoTime = 0.0

    init() {
        let fleet = (Archive.load(Fleet.self, "voitures", in: Archive.root) ?? .first).sound
        self.fleet = fleet
        preferences = Archive.load(Preferences.self, "preferences", in: Archive.root) ?? Preferences()
        links = Archive.load(LinkBook.self, "connecteurs", in: Archive.root) ?? LinkBook()
        Archive.car = fleet.current.folder
        garage = Archive.load(GarageData.self, "garage") ?? GarageData()
        let known = Archive.load(Vehicle.self, "profil")
        vehicle = known ?? Vehicle()
        welcome = known == nil
        reports = Archive.load([Report].self, "rapports") ?? []
        backups = Archive.load([UnitBackup].self, "calculateurs") ?? []
        captures = Archive.load([Capture].self, "mesures") ?? []
        book = Archive.load(RepairBook.self, "reparations") ?? RepairBook()
        drive = DriveStore(directory: Archive.directory.appending(path: "roulages"))
        service = ServiceStore(directory: Archive.directory)
        maps = MapStore(car: Archive.directory)
        judge()
        stage.tap = { [weak self] part in self?.touched(part) }
        warn()
        // A wireless connector waits for the first question: nothing is sent when the app opens.
        if let last = links.last, last.kind != .kkl, last.kind != .serial { use(.connector(last)) }
    }
    private func warn() {
        guard !Archive.damaged.isEmpty else { return }
        error = "Illisible : " + Archive.damaged.joined(separator: ", ") + ". L’app a gardé l’original à côté et repart de zéro pour cette partie. Tu peux restaurer une sauvegarde depuis Réglages, Mes données."
        Archive.forget()
    }

    @discardableResult private func store<T: Encodable>(_ value: T, _ name: String) -> Bool {
        guard !restoring, !reading else { return false }
        do { try Archive.store(value, name); return true } catch { self.error = "Enregistrement impossible. " + error.localizedDescription; return false }
    }
    /// A slider changes the car many times per second, the disk only needs the last one.
    @ObservationIgnored private var saving: Task<Void, Never>?
    private func storeGarage() {
        guard !reading else { return }
        saving?.cancel()
        saving = Task {
            try? await Task.sleep(for: .seconds(0.5))
            if !Task.isCancelled { flush() }
        }
    }
    func flush() {
        guard saving != nil else { return }
        saving?.cancel()
        saving = nil
        store(garage, "garage")
        card()
    }

    // MARK: Cars

    /// Name and colour shown in the list of cars.
    private func card() {
        guard let index = fleet.cars.firstIndex(where: { $0.id == fleet.active }) else { return }
        var next = fleet
        next.cars[index].name = vehicle.name
        next.cars[index].summary = vehicle.motor == nil ? "" : vehicle.summary
        next.cars[index].rgb = garage.current.finish.rgb
        if next != fleet { save(next) }
    }
    @discardableResult private func save(_ next: Fleet) -> Bool {
        do { try Archive.store(next, "voitures", in: Archive.root); fleet = next; return true } catch {
            self.error = "Enregistrement impossible. " + error.localizedDescription
            return false
        }
    }
    func select(_ car: CarCard) {
        guard canTransfer, car.id != fleet.active, fleet.cars.contains(car) else { return }
        flush()
        var next = fleet
        next.active = car.id
        if save(next) { enter(); say(vehicle.name) }
    }
    /// A new car starts with the questions of the first launch.
    func addCar() {
        guard canTransfer else { return }
        flush()
        let id = UUID()
        var next = fleet
        next.cars.append(CarCard(id: id, folder: id.uuidString, name: "Ma Golf \(fleet.cars.count + 1)", summary: "", rgb: 0x2B3AD6))
        next.active = id
        guard save(next) else { return }
        enter()
        vehicle.name = next.current.name
        path = []
        welcome = true
    }
    /// The folder goes to the bin of the Mac, from where it can come back.
    func removeCar(_ car: CarCard) {
        guard canTransfer, fleet.cars.count > 1, car.folder != nil || car.id != fleet.active else { return }
        guard let folder = car.folder else { return }
        flush()
        var next = fleet
        next.cars.removeAll { $0.id == car.id }
        if next.active == car.id { next.active = next.cars[0].id }
        do {
            if FileManager.default.fileExists(atPath: Archive.folder(folder).path) {
                try FileManager.default.trashItem(at: Archive.folder(folder), resultingItemURL: nil)
            }
        } catch { self.error = error.localizedDescription; return }
        let moved = next.active != fleet.active
        guard save(next) else { return }
        if moved { enter() }
        say(car.name + " mise à la corbeille")
    }
    /// Everything of the previous car leaves the memory before the next one comes in.
    private func enter() {
        saving?.cancel()
        saving = nil
        Archive.car = fleet.current.folder
        Archive.forget()
        let contents = (Archive.load(GarageData.self, "garage") ?? GarageData(), Archive.load(Vehicle.self, "profil"))
        reports = Archive.load([Report].self, "rapports") ?? []
        backups = Archive.load([UnitBackup].self, "calculateurs") ?? []
        captures = Archive.load([Capture].self, "mesures") ?? []
        book = Archive.load(RepairBook.self, "reparations") ?? RepairBook()
        basket = []
        drive = DriveStore(directory: Archive.directory.appending(path: "roulages"))
        service = ServiceStore(directory: Archive.directory)
        maps = MapStore(car: Archive.directory)
        unsaved = nil
        stranger = nil
        reading = true
        garage = contents.0
        vehicle = contents.1 ?? Vehicle()
        reading = false
        forgetLink()
        warn()
    }
    @ObservationIgnored private var reading = false
    /// Form left before saving, given back when the same page opens again.
    private(set) var captures = [Capture]()
    func keep(_ capture: Capture) {
        // The practice car never pushes a real measurement out.
        let same = captures.filter { $0.demo == capture.demo }, oldest = same.count >= 60 ? same.min { $0.date < $1.date } : nil
        let next = [capture] + captures.filter { $0.id != oldest?.id }
        if store(next, "mesures") { captures = next; say(oldest == nil ? "Mesure gardée" : "Mesure gardée, la plus ancienne a été retirée") }
    }
    func discard(_ capture: Capture) {
        let next = captures.filter { $0.id != capture.id }
        if store(next, "mesures") { captures = next }
    }

    // MARK: Repairs

    /// Articles ticked for the next order.
    var basket = Set<UUID>()
    /// Part of the car being chosen for a declaration.
    var picking: Zone? { didSet { if picking != oldValue { mark(); if let picking { stage.look(picking.shot.outside) } } } }
    @discardableResult func edit(_ change: (inout RepairBook) -> Void) -> Bool {
        var next = book
        change(&next)
        guard next != book else { return true }
        do { try next.check() } catch { self.error = error.localizedDescription; return false }
        guard store(next, "reparations") else { return false }
        book = next
        judge()
        return true
    }
    private func judge() {
        state = CarState(book: book, memories: reports.filter { ($0.mode == .simulation) == demo }.flatMap(\.memories), demo: demo)
        if place == .state { mark() }
    }

    var unsaved: (place: Place, draft: ServiceDraft)?
    func say(_ text: String) { toast = Event(text: text) }

    /// A configuration shown while the pointer is over it.
    var trying: Configuration?
    var build: Configuration { trying ?? garage.current }
    var analyses: [Analysis] { Analysis.range(for: labels(for: .engine), diesel: vehicle.family.diesel) }
    func analysis(_ id: String) -> Analysis? {
        analyses.first { $0.id == id } ?? (id.hasPrefix("groupe-") ? Int(id.dropFirst(7)).flatMap { Analysis.trace($0, labels: labels(for: .engine)) } : nil)
    }

    // MARK: Labels

    /// Families that can describe this control unit, the best guess first.
    func manuals(for module: Module) -> [UnitLabels] {
        let identity = unit?.module == module ? unit?.identity : vehicle.verified[module.id]
        let engine = vehicle.engine.isEmpty && demo ? "AJM" : vehicle.engine
        return UnitLabels.candidates(UnitLabels.all, for: module, engine: engine, identity: identity ?? "")
    }
    func labels(for module: Module) -> UnitLabels? {
        let list = manuals(for: module)
        return list.first { $0.id == vehicle.labels?[module.id] } ?? list.first
    }
    func outputs(of module: Module) -> [Int: String] { UnitLabels.outputs(UnitLabels.all, for: module) }
    var demo: Bool { source == .demo }

    // MARK: Moving around

    func open(_ place: Place) { path.append(place) }
    func back() { if !path.isEmpty { path.removeLast() } }

    func open(_ item: CarState.Item) {
        switch item.source {
        case .repair(let id): open(.repair(id))
        case .fault(let module, let fault, _): open(.fault(module, fault))
        }
    }

    private var garaged: Bool { path.first == .garage }

    private func travel(from old: [Place]) {
        forward = path.count >= old.count
        pointed = nil
        glance?.cancel()
        trying = nil
        stage.assembly = AssemblyState()
        if !garaged || old.first != .garage || place == .garage { stage.rest() }
        if place != .scan && scanning { scanner?.cancel() }
        if place != .checkup && place != .scan && checking { scanner?.cancel(); scanRound += 1; checking = false }
        stage.hovered = nil
        if case .outputs = place {} else { aim = nil }
        if case .declare = place {} else { picking = nil }
        if case .repair(let id) = place, let zone = book.repairs.first(where: { $0.id == id })?.zone { stage.look(zone.shot) }
        else { stage.look(place?.shot ?? .hero) }
        switch place {
        case .comfort(.cluster), .meter, .live, .drive: stage.needles = Sample(rpm: 0, speed: 0, coolant: 50)
        case .lights: stage.twin.beam = .low
        default: break
        }
        mark()
        connect(to: module(of: place))
    }

    /// Control unit needed by a page. Its session stays open from one page to the next.
    private func module(of place: Place?) -> Module? {
        switch place {
        case .unit(let m), .faults(let m), .blocks(let m), .basics(let m), .basic(let m, _), .access(let m), .outputs(let m), .info(let m), .comfort(let m), .channels(let m),
            .coding(let m): m
        case .fault(let m, _): path.contains(.faults(m)) ? m : nil
        case .analysis: .engine
        case .backup(let id): backups.first { $0.id == id }.flatMap { $0.demo == demo ? $0.module : nil }
        default: nil
        }
    }

    /// A code looked up in the search, not read from a car.
    var lookup: Bool { if case .fault = place { path.count == 2 } else { false } }
    /// Markers of the present page.
    func mark() {
        if let picking {
            stage.pins = Zone.choices.map { Pin(id: $0.rawValue, title: $0.title, anchor: $0.anchor, tone: .info, spot: $0 != picking) }
            return
        }
        switch place {
        case .state:
            stage.pins = state.items.map { Pin(id: $0.id, title: $0.short, anchor: $0.zone.anchor, tone: $0.urgency.tone) }
            return
        case .repair(let id), .finish(let id):
            stage.pins = book.repairs.first { $0.id == id }.map { [Pin(id: id.uuidString, title: $0.zone.title, anchor: $0.zone.anchor, tone: book.stage($0).open ? $0.urgency.tone : .good)] } ?? []
            return
        default: break
        }
        var found: [(Module, Fault)] = []
        switch place {
        case .scan where can(.units): found = report?.faults.map { ($0.module, $0.fault) } ?? []
        case .scan, .checkup: found = checkup?.faults.map { (.engine, $0) } ?? []
        case .report(let id): found = reports.first { $0.id == id }?.faults.map { ($0.module, $0.fault) } ?? []
        case .fault(let module, let fault): found = [(module, fault)]
        case .faults(let module): found = memory.map { (module, $0) }
        default: break
        }
        stage.pins = found.map { module, fault in
            Pin(id: module.id + fault.text, title: fault.label, anchor: (fault.entry?.zone ?? module.zone).anchor,
                tone: lookup ? .info : fault.sporadic ? .watch : .fault)
        }
    }

    func pressed(_ pin: Pin) {
        if picking != nil { picking = Zone(rawValue: pin.id); return }
        if place == .state { state.items.first { $0.id == pin.id }.map(open); return }
        let list = (place.flatMap { place -> [(module: Module, fault: Fault)]? in
            if case .report(let id) = place { return reports.first { $0.id == id }?.faults }
            if case .faults(let module) = place { return memory.map { (module, $0) } }
            if place == .checkup || !can(.units) { return checkup?.faults.map { (Module.engine, $0) } }
            return place == .scan ? report?.faults : nil
        }) ?? []
        if let hit = list.first(where: { $0.module.id + $0.fault.text == pin.id }) { open(.fault(hit.module, hit.fault)) }
    }

    private func touched(_ part: Part) {
        switch part {
        case .wheel: if place != .wheels { path = [.garage, .wheels] }
        case .wheelRim:
            if place != .cabin { path = [.garage, .cabin] }
            garage.current.wheel = build.wheel == 1 ? 0 : 1
        default: break
        }
    }

    // MARK: Connector

    var connector: Connector? { if case .connector(let c) = source { c } else { nil } }
    /// What the present source can do. Everything while nothing is chosen, so that pages explain themselves.
    func can(_ feature: Feature) -> Bool { source == .none || link?.features.contains(feature) ?? false }

    func update(ports found: [String]) {
        guard found != ports else { return }
        let new = found.filter { !ports.contains($0) }
        ports = found
        if let port = new.first, !drive.recording, !scanning, !checking, !busy {
            // The same chip serves some ELM327 cables: the owner's earlier choice wins.
            let known = links.known.first { $0.address == port }
            use(.connector(known ?? Connector(kind: .kkl, name: "Câble KKL", address: port)))
            say(known?.kind == .serial ? "ELM327 détecté" : "Câble détecté")
            if preferences.scan, known?.kind != .serial, path.isEmpty, !welcome { path = [.diagnostic, .scan]; startScan(all: false) }
        } else if let connector, connector.kind == .kkl, !found.contains(connector.address), !drive.recording, !busy {
            use(.none)
            say("Câble débranché")
        }
    }

    func use(_ next: Source) {
        guard !drive.recording, !busy, next != source else { return }
        source = next
        if case .connector(let connector) = next {
            var book = links
            book.known.removeAll { $0.id == connector.id }
            book.known.insert(connector, at: 0)
            book.last = connector
            if book != links { links = book; try? Archive.store(book, "connecteurs", in: Archive.root) }
        }
        forgetLink()
    }
    /// Page chosen by the owner for the opening of the app.
    func arrive() {
        guard !arrived else { return }
        arrived = true
        if !welcome, path.isEmpty { path = preferences.start.path }
    }
    @ObservationIgnored private var arrived = false
    /// The demonstration car, then back to the connector in use before it.
    func swapDemo() {
        guard demo else { use(.demo); return }
        let back = links.last.flatMap { last in last.kind != .kkl && last.kind != .serial || ports.contains(last.address) ? last : nil }
        use(back.map(Source.connector) ?? .none)
    }
    func forget(_ connector: Connector) {
        if self.connector == connector { use(.none) }
        links.known.removeAll { $0.id == connector.id }
        if links.last?.id == connector.id { links.last = nil }
        try? Archive.store(links, "connecteurs", in: Archive.root)
    }
    /// New link, empty bench.
    private func forgetLink() {
        scanner?.cancel()
        scanRound += 1
        scanning = false
        checking = false
        bench += 1
        let old = link
        link = switch source {
        case .demo: car
        case .connector(let connector): connector.link()
        case .none: nil
        }
        linkState = demo ? .ready(name: "Voiture de démo", volts: 14.1) : .idle
        report = nil
        checkup = nil
        scan = []
        unit = nil
        unitError = nil
        memory = []
        judge()
        mark()
        let earlier = session
        session = Task {
            await earlier?.value
            await old?.close()
        }
        connect(to: module(of: place), again: true)
    }

    /// Asks the connector for its name, without waking the car.
    func tryLink() async {
        guard let link, linkState != .checking, !drive.busy, !scanning, !checking else { return }
        let round = bench
        linkState = .checking
        await session?.value
        do {
            let name = try await link.identify()
            let volts = try? await link.voltage()
            guard round == bench else { return }
            linkState = .ready(name: name, volts: volts ?? nil)
        } catch { if round == bench { linkState = .failed(error.localizedDescription) } }
    }

    /// Changes when the pages of a control unit have to forget what they show: other source, other unit.
    private(set) var bench = 0
    @ObservationIgnored private var known = [Module: String]()
    /// Session on the line. An answer meant for an earlier one is dropped.
    @ObservationIgnored private var round = 0
    @ObservationIgnored private var scanRound = 0
    func needsUnit(_ place: Place) -> Bool { module(of: place) != nil }
    /// The cable left during a drive, which kept it as source until the end.
    func settleLink() { if let connector, connector.kind == .kkl, !ports.contains(connector.address) { use(.none) } }

    private(set) var memory = [Fault]()
    private(set) var memoryRead = false

    /// Closes the session with the car before the app quits.
    func hangUp() async {
        scanner?.cancel()
        await scanner?.value
        // A write always ends before the app quits.
        while busy { try? await Task.sleep(for: .milliseconds(50)) }
        await link?.close()
    }
    func reconnect() { connect(to: module(of: place), again: true) }

    private func connect(to module: Module?, again: Bool = false) {
        guard again || (opening ?? unit?.module) != module || unitError != nil else { return }
        let previous = session
        previous?.cancel()
        round += 1
        unit = nil
        unitError = nil
        test = nil
        memory = []
        memoryRead = false
        let module = can(.units) ? module : nil
        opening = link == nil ? nil : module
        guard let link else { return }
        session = Task {
            await previous?.value
            await link.close()
            guard let module, !Task.isCancelled else { return }
            do {
                let info = try await link.open(module)
                guard !Task.isCancelled else { return }
                if let before = known[module], before != info.identity { bench += 1 }
                known[module] = info.identity
                unit = info
            } catch {
                if !Task.isCancelled { unitError = error.localizedDescription }
            }
            if !Task.isCancelled { opening = nil }
        }
    }

    /// Asks the open control unit. A lost session is shown on the page.
    func ask<T: Sendable>(_ job: @escaping @Sendable (any ControlUnit) throws -> T) async throws -> T {
        guard let link, unit != nil else { throw LinkError.closed }
        let round = round
        // Leaving a page must not cut an exchange in two: the control unit would drop the session.
        let result = await Task { try await link.run(job) }.result
        guard round == self.round else { throw Elsewhere() }
        do {
            let value = try result.get()
            try Task.checkCancellation()
            return value
        } catch let error as LinkError where ![.refused, .unsupported].contains(error) {
            unit = nil
            unitError = error.localizedDescription
            throw error
        }
    }

    /// Leaves no output running behind a page.
    func stopTest() async {
        guard let clean = try? await ask({ $0.stop() }) else { return }
        if !clean { reconnect() }
    }

    // MARK: Faults

    func readFaults() async {
        do { memory = try await ask { try $0.faults() }; memoryRead = true } catch { report(error) }
        mark()
    }
    func clearFaults() async {
        guard canWrite, !busy, !memory.isEmpty, let unit else { return }
        busy = true
        defer { busy = false }
        let before = memory, count = memory.count
        do {
            // What is about to disappear stays in a report. No report on the disk, no erasing.
            let reading = try await ask { Reading(unit.module, unit.transport, $0, faults: before) }
            guard keep(Report(mode: demo ? .simulation : .usb, readings: [reading], leaving: true)) else { return }
            let after = try await ask { try $0.clearFaults() }
            memory = after
            let again = try await ask { Reading(unit.module, unit.transport, $0, faults: after) }
            keep(Report(mode: demo ? .simulation : .usb, readings: [again], erased: true))
            say(memory.isEmpty ? plural(count, "défaut") + " effacé" + (count > 1 ? "s" : "") : plural(memory.count, "défaut") + " toujours présent" + (memory.count > 1 ? "s" : ""))
        } catch { report(error) }
        mark()
    }
    /// The page already shows a lost session, and nobody waits for an abandoned answer.
    func report(_ error: any Error) {
        if !(error is CancellationError), !(error is Elsewhere), unitError == nil { self.error = error.localizedDescription }
    }

    // MARK: Access code

    enum Access: Equatable { case accepted(coding: Int?), refused(String) }
    /// One code, one attempt. The coding is copied first, because some codes change it.
    func login(_ code: Int) async -> Access? {
        guard canWrite, let unit, !busy, unit.capabilities.contains(.login), (0...65_535).contains(code) else { return nil }
        busy = true
        defer { busy = false }
        let module = unit.module, demo = demo
        do {
            if let coding = unit.coding {
                backups.insert(UnitBackup(address: module.id, identity: unit.identity, coding: coding, channels: [:], demo: demo), at: 0)
                try Archive.store(backups, "calculateurs")
            }
            try await ask { try $0.login(code) }
            self.unit = try await ask { [transport = unit.transport] in $0.info(module, transport: transport) }
            return .accepted(coding: self.unit?.coding)
        } catch LinkError.refused { return .refused("Le calculateur a refusé ce code.") } catch {
            return .refused(error.localizedDescription)
        }
    }

    // MARK: Writing

    /// Writing over the cable starts once the owner has recognised this control unit.
    var canWrite: Bool { unit.map { demo || vehicle.verified[$0.module.id] == $0.identity } ?? false }
    func recognise() { if let unit, !demo { vehicle.verified[unit.module.id] = unit.identity } }

    enum Outcome { case nothing, partly, checked }

    /// Backup, write, new reading.
    func write(_ changes: [Change]) async -> Outcome {
        guard canWrite, let unit, !changes.isEmpty, !busy else { return .nothing }
        busy = true
        defer { busy = false }
        let module = unit.module, demo = demo, identity = unit.identity
        var done = 0, started = false
        do {
            let backup = try await ask { try $0.backup(module, for: changes, demo: demo) }
            backups.insert(backup, at: 0)
            // No write without a copy on the disk.
            try Archive.store(backups, "calculateurs")
            for change in changes {
                started = true
                try await ask { try $0.apply(change, to: module, expecting: identity) }
                done += 1
            }
            self.unit = try await ask { [transport = unit.transport] in $0.info(module, transport: transport) }
            say("Écrit et relu")
            return .checked
        } catch {
            guard started else { report(error); return .nothing }
            // Say exactly how far it went. A refusal changes nothing, anything else leaves a doubt.
            let refused = (error as? LinkError) == .refused || [.protected, .range, .identity].contains(error as? WriteError)
            if done == 0, refused { self.error = "Rien n’a été écrit. " + error.localizedDescription; return .nothing }
            let kept = done == 0 ? "" : "\(plural(done, "changement")) sur \(changes.count) écrit\(done > 1 ? "s" : "") et relu\(done > 1 ? "s" : ""). "
            self.error = kept + (refused ? "Le suivant a été refusé. " : "Le dernier n’a pas pu être vérifié : relis-le avant de continuer. ") + error.localizedDescription
            if let now = try? await ask({ [transport = unit.transport] in $0.info(module, transport: transport) }) { self.unit = now }
            return .partly
        }
    }

    // MARK: Scan

    func startScan(all: Bool) {
        guard let link, !scanning, !checking, !busy, can(.units) else { return }
        let modules = all ? Module.usb : Module.common
        scan = modules.map { ($0, .waiting) }
        report = nil
        scanning = true
        mark()
        let mode: Mode = demo ? .simulation : .usb
        scanRound += 1
        let round = scanRound, earlier = scanner, home = fleet.active
        func set(_ index: Int, _ state: ScanState) { if round == scanRound, scan.indices.contains(index) { scan[index].state = state } }
        scanner = Task {
            var result = Report(mode: mode)
            await earlier?.value
            await session?.value
            for (index, module) in modules.enumerated() {
                if Task.isCancelled { break }
                set(index, .reading)
                if round == scanRound { withAnimation(Theme.motion) { stage.look(module.zone.shot.outside) } }
                do {
                    let reading = try await link.read(module)
                    result.readings.append(reading)
                    set(index, reading.codes.map { $0.isEmpty ? .clean : .faulty($0.count) } ?? .unread)
                } catch is CancellationError {
                    set(index, .waiting)
                    break
                } catch LinkError.silent {
                    set(index, .absent)
                } catch let failure as LinkError where failure.final {
                    set(index, .failed(failure.localizedDescription))
                    result.failures[module.id] = failure.localizedDescription
                    error = failure.localizedDescription
                    break
                } catch {
                    set(index, .failed(error.localizedDescription))
                    result.failures[module.id] = error.localizedDescription
                }
                if round == scanRound { report = result }
                if place == .scan { mark() }
            }
            if !result.readings.isEmpty, home == fleet.active { receive(result) }
            guard round == scanRound else { return }
            if !result.readings.isEmpty { report = result }
            scanning = false
            if place == .scan { stage.look(Place.scan.shot); mark() }
        }
    }
    func stopScan() { scanner?.cancel() }

    // MARK: Generic check of the engine

    private(set) var checkup: OBDReport?
    private(set) var checking = false
    private(set) var checkError: String?

    func startCheckup() {
        guard let link, !scanning, !checking, !busy, linkState != .checking, !drive.busy else { return }
        checking = true
        checkError = nil
        let mode: Mode = demo ? .simulation : .usb
        scanRound += 1
        let round = scanRound, earlier = scanner, transport = connector?.kind.title ?? "Voiture de démo"
        scanner = Task {
            await earlier?.value
            await session?.value
            do {
                let result = try await link.checkup()
                await link.close()
                guard round == scanRound else { return }
                checkup = result
                if case .ready(let name, _) = linkState { linkState = .ready(name: name, volts: result.voltage) }
                receive(Report(mode: mode, readings: [Reading(result, transport: transport)], check: result))
            } catch {
                await link.close()
                if round == scanRound, !(error is CancellationError) { checkError = error.localizedDescription }
            }
            if round == scanRound { checking = false }
            mark()
        }
    }
    /// Erases the engine memory after a last reading, kept in the reports.
    func clearCheckup() async {
        guard let link, checkup != nil, !checking, !busy, !scanning else { return }
        busy = true
        defer { busy = false }
        do {
            let before = try await link.checkup()
            guard keep(Report(mode: demo ? .simulation : .usb, readings: [Reading(before, transport: connector?.kind.title ?? "Voiture de démo")], check: before, leaving: true)) else { return }
            try await link.clearOBD()
            let after = try await link.checkup()
            checkup = after
            keep(Report(mode: demo ? .simulation : .usb, readings: [Reading(after, transport: connector?.kind.title ?? "Voiture de démo")], check: after, erased: true))
            say(checkup?.faults.isEmpty == true ? "Mémoire du moteur effacée" : "Un défaut est toujours présent")
        } catch { self.error = error.localizedDescription }
        await link.close()
        mark()
    }

    /// A reading that seems to come from another car, waiting for the owner's answer.
    struct Stranger { let report: Report, reason: String }
    private(set) var stranger: Stranger?
    private func receive(_ report: Report) {
        if let reason = foreign(report) { stranger = .init(report: report, reason: reason) } else { keep(report) }
    }
    func settle(stranger keeping: Bool) {
        if keeping, let stranger { keep(stranger.report) }
        stranger = nil
    }
    private func foreign(_ report: Report) -> String? {
        guard report.mode != .simulation else { return nil }
        if let vin = report.check?.vin, let serial, vin != serial { return "Le moteur donne un autre numéro de châssis que d’habitude." }
        func engine(_ report: Report) -> String? { report.check == nil ? report.readings.first { $0.address == Module.engine.id }.flatMap { partNumber(in: $0.identity) } : nil }
        guard let now = engine(report), let known = reports.lazy.filter({ $0.mode != .simulation }).compactMap(engine).first, now != known else { return nil }
        return "Le calculateur moteur porte la référence \(now), et non \(known)."
    }

    @discardableResult private func keep(_ report: Report) -> Bool {
        reports.insert(report, at: 0)
        let linked = Set(service.log.entries.flatMap(\.reports)).union(book.repairs.flatMap { $0.sightings.filter(\.found).map(\.report) })
        if !service.unreadable {
            var seen = [Bool: Int]()
            reports = reports.filter { item in
                seen[item.mode == .simulation, default: 0] += 1
                return seen[item.mode == .simulation]! <= 200 || linked.contains(item.id)
            }
        }
        let kept = store(reports, "rapports")
        edit { book in for memory in report.memories { book.observe(memory, demo: report.mode == .simulation) } }
        judge()
        return kept
    }
    func remove(report id: UUID) {
        reports.removeAll { $0.id == id }
        store(reports, "rapports")
        judge()
    }

    // MARK: Driving

    func startDrive() {
        guard !drive.busy, !scanning, !checking, !busy, linkState != .checking, source != .none else { return }
        demoTime = 0
        let start = session
        Task {
            await start?.value
            if let link { await link.close() }
            if demo {
                drive.start(simulation: Scenario.road.rawValue, link: nil)
                drive.append(Sample.make(.road, time: 0))
            } else { drive.start(simulation: nil, link: link) }
        }
    }
    /// The demonstration car moves on once per second.
    func beat() {
        guard drive.current?.header.simulation != nil else { return }
        demoTime += 1
        drive.append(Sample.make(.road, time: demoTime))
    }
    func demoPace(moving: Bool) { Task { await car.run(moving ? .road : .idle) } }

    // MARK: Backup

    var canTransfer: Bool { !restoring && !busy && !scanning && !checking && !drive.busy && !service.busy }
    func reload(_ contents: BackupContents) {
        saving?.cancel()
        saving = nil
        garage = contents.garage
        vehicle = contents.vehicle
        reports = contents.reports
        backups = contents.units
        captures = contents.captures
        book = contents.repairs
        basket = []
        drive.reload()
        service.reload()
        maps = MapStore(car: Archive.directory)
        use(.none)
        judge()
        mark()
    }
}

/// The session changed while an answer was on its way.
struct Elsewhere: LocalizedError { var errorDescription: String? { "La liaison a changé pendant l’échange." } }

extension Shot {
    /// During a scan the camera stays outside the car.
    var outside: Shot { inside ? .above : self }
}
