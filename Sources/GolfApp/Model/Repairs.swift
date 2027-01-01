import GolfCore
import SwiftUI

extension Zone {
    var service: ServiceKind {
        switch self {
        case .engine, .turbo, .injection, .exhaust, .gearbox, .tank, .cooling: .engine
        case .frontLeft, .frontRight, .rearLeft, .rearRight, .underbody, .steering: .tyres
        case .pedals: .brakes
        case .battery, .cluster, .console, .comfort, .lights, .climate: .electric
        default: .body
        }
    }
}
extension Urgency {
    var tone: Pin.Tone { switch self { case .watch: .info; case .soon: .watch; case .stop: .fault } }
    var symbol: String { switch self { case .watch: "eye"; case .soon: "wrench.adjustable"; case .stop: "exclamationmark.octagon.fill" } }
}
extension RepairStage {
    var color: Color {
        switch self {
        case .returned: Theme.red
        case .declared, .toOrder: Theme.amber
        case .waiting, .planned: Theme.indigo
        case .ready, .toCheck, .closed: Theme.green
        }
    }
}
extension Repair.Kind {
    var symbol: String {
        switch self {
        case .damage: "wrench.adjustable"
        case .trouble: "exclamationmark.bubble"
        case .code: "exclamationmark.triangle"
        case .upgrade: "sparkles"
        }
    }
    var hint: String {
        switch self {
        case .damage: "Rotule usée, phare fêlé"
        case .trouble: "Perte de puissance en côte"
        case .code: "Débitmètre"
        case .upgrade: "Ressorts courts, feux clairs"
        }
    }
}
extension CarState.Item {
    /// Fits on a label held on the car.
    var short: String {
        if case .fault(_, let fault, _) = source { return fault.label }
        return title.count > 22 ? title.prefix(21) + "…" : title
    }
}

extension Workshop {
    var repairs: [Repair] { book.active(demo: demo) }
    /// Without those attached to a repair of the demonstration car once it is gone.
    var stock: [Article] {
        let hidden = Set(book.repairs.filter { $0.removedAt != nil || ($0.demo && !demo) }.map(\.id))
        return book.articles.filter { $0.repair.map(hidden.contains) != true }
    }
    func articles(_ stage: ArticleStage) -> [Article] { stock.filter { book.stage($0) == stage } }

    /// Turns a fault that was read into a repair to follow.
    func follow(_ module: Module, _ fault: Fault) {
        var repair = Repair(title: fault.title, kind: .code, zone: fault.entry?.zone ?? module.zone, urgency: fault.urgency, code: fault.code, module: module.id, demo: demo)
        repair.steps = (fault.entry?.checks ?? []).map { Repair.Step($0) }
        let earlier = reports.filter { ($0.mode == .simulation) == demo }.flatMap(\.memories)
        if edit({ book in
            book.repairs.append(repair)
            for memory in earlier where memory.faults.contains(where: { $0.code == fault.code }) { book.observe(memory, demo: demo) }
        }) { path = [.repairs, .worklist, .repair(repair.id)] }
    }

    /// The service book gets the work and its cost first, the repair closes only then.
    func finish(_ id: UUID, _ done: Repair.Done, fitting: Set<UUID>) async {
        var done = done, next = book
        next.complete(id, done, fitting: fitting)
        guard let repair = next.repairs.first(where: { $0.id == id }) else { return }
        if !repair.demo, !service.unreadable {
            var entry = Intervention(title: repair.title, kind: repair.zone.service, date: done.date, operation: repair.kind == .upgrade ? .service : .repair)
            entry.odometer = done.km
            entry.workshop = done.workshop
            entry.cost = next.lastCost(of: repair)
            let list = next.articles(of: id).filter { $0.fitted == done.date }.map { "\($0.quantity) × \($0.name)" + ($0.reference.isEmpty ? "" : ", \($0.reference)") }
            entry.notes = ([done.note] + list).filter { !$0.isEmpty }.joined(separator: "\n")
            var log = service.log
            log.record(entry)
            do { try await service.save(log) } catch { self.error = "Le carnet n’a pas pu être complété, la réparation reste ouverte. " + error.localizedDescription; return }
            done.entry = entry.id
        }
        if edit({ $0.complete(id, done, fitting: fitting) }) {
            say(repair.code == nil ? "Réparation terminée" : "Faite. Un scan dira si le défaut est parti")
            path = [.repairs, .worklist, .repair(id)]
        }
    }
    /// Marked as done too early: its line leaves the service book.
    func reopen(_ repair: Repair) async {
        if let entry = repair.done?.entry, let index = service.log.entries.firstIndex(where: { $0.id == entry }) {
            var log = service.log
            log.entries[index].removedAt = .now
            do { try await service.save(log) } catch { self.error = error.localizedDescription; return }
        }
        edit { $0.undo(repair.id) }
    }
}
