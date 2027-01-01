import Agent
import Foundation
import GolfCore

/// Repairs, parts, orders and the service book.
extension AgentDesk {
    func records(_ name: String, _ a: Arguments) async throws -> JSON {
        let id = a.text("id")
        switch name {
        case "zone search":
            let text = a.list("text").joined(separator: " ")
            return .array(Zone.search(text).map { zone in ["zone": .string(zone.rawValue), "title": .string(zone.title), "area": .text(Zone.Area.allCases.first { $0.zones.contains(zone) }?.rawValue)] })
        case "repair list": return .array(w.repairs.filter { a.on("all") == true || w.book.stage($0) != .closed }.sorted { ($1.urgency, $0.created) < ($0.urgency, $1.created) }.map { line($0) })
        case "repair show": return whole(try repair(id))
        case "repair add":
            var item = Repair(title: a.text("title")!)
            item.zone = Zone.guess(item.title) ?? .engine
            try fill(&item, a)
            try edit { $0.repairs.append(item) }
            return whole(item)
        case "repair follow":
            let module = try module(a.text("unit")), code = try code(a.text("code"))
            guard let fault = w.state.items.lazy.compactMap({ item -> Fault? in if case .fault(module, let fault, _) = item.source, fault.code == code { fault } else { nil } }).first else {
                if let known = w.book.repair(for: code, module: module.id, demo: w.demo) { throw Refusal(.failed, "Ce défaut est déjà suivi.", hint: "golfiv repair show " + short(known.id)) }
                throw Refusal(.missing, "Ce défaut n’est pas dans la dernière lecture de ce calculateur.", hint: "golfiv state")
            }
            try navigable()
            w.follow(module, fault)
            guard let item = w.book.repair(for: code, module: module.id, demo: w.demo) else { throw Refusal(.failed, reason()) }
            return whole(item)
        case "repair edit":
            var item = try repair(id)
            try fill(&item, a)
            return try keep(item)
        case "repair step":
            var item = try repair(id)
            let text = a.text("text")!
            if a.has("done"), let rank = Int(text) {
                guard item.steps.indices.contains(rank - 1) else { throw Refusal(.missing, "Cette réparation compte \(plural(item.steps.count, "étape")).") }
                item.steps[rank - 1].done = a.on("done")!
            } else {
                item.steps.append(.init(text))
                item.steps[item.steps.count - 1].done = a.on("done") ?? false
            }
            return try keep(item)
        case "repair finish": return try await finish(try repair(id), a)
        case "repair reopen":
            let item = try repair(id)
            guard item.done != nil else { throw Refusal(.failed, "Cette réparation est déjà ouverte.") }
            if w.book.stage(item) == .returned { try edit { $0.resume(item.id) } } else { await w.reopen(item) }
            let next = try repair(id)
            guard next.done == nil else { throw Refusal(.failed, reason()) }
            return whole(next)
        case "repair remove":
            let item = try repair(id)
            leave { if case .repair(item.id) = $0 { true } else { false } }
            try edit { $0.remove(repair: item.id) }
            return ["removed": .string(short(item.id)), "title": .string(item.title)]

        case "part list":
            let stage = a.text("stage").flatMap(Command.stages.firstIndex).flatMap(ArticleStage.init), owner = try a.text("repair").map { try repair($0).id }
            return .array(w.stock.filter { (stage == nil || w.book.stage($0) == stage) && (owner == nil || $0.repair == owner) }.map { line($0) })
        case "part add":
            var part = Article(name: a.text("name")!)
            try fill(&part, a)
            return try put(part, a)
        case "part edit":
            var part = try article(id)
            try fill(&part, a)
            return try put(part, a)
        case "part remove":
            let part = try article(id)
            try edit { $0.remove(article: part.id) }
            return ["removed": .string(short(part.id)), "name": .string(part.name)]

        case "order list": return .array(w.orders.filter { a.on("all") == true || !w.book.arrived($0) }.map { line($0) })
        case "order add":
            let parts = try a.list("part").map(article)
            guard parts.allSatisfy({ w.book.stage($0) == .toOrder }) else { throw Refusal(.failed, "Seules des pièces à commander entrent dans une nouvelle commande.", hint: "golfiv part list --stage to-order") }
            var order = Order()
            try fill(&order, a)
            try edit { book in
                book.orders.append(order)
                for part in parts { book.put(part, .ordered(order.id)) }
            }
            return line(order)
        case "order edit":
            var order = try self.order(id)
            try fill(&order, a)
            try edit { book in book.orders.firstIndex { $0.id == order.id }.map { book.orders[$0] = order } }
            return line(order)
        case "order receive":
            let order = try self.order(id)
            try edit { $0.receive(order: order.id) }
            return line(order)
        case "order cancel":
            let order = try self.order(id)
            guard w.book.articles(in: order.id).allSatisfy({ $0.fitted == nil }) else { throw Refusal(.failed, "Une pièce de cette commande est déjà montée.") }
            leave { $0 == .order(order.id) }
            try edit { $0.cancel(order: order.id) }
            return ["cancelled": .string(short(order.id))]

        case "service list": return .array(w.service.log.history.sorted { $0.date > $1.date }.prefix(max(1, a.whole("limit") ?? 20)).map(line))
        case "service due":
            return .array(w.service.log.reminders.map { ["id": .string(short($0.id)), "title": .string($0.title), "state": .string($0.state.label), "daysLeft": .whole($0.daysLeft), "kmLeft": .whole($0.kilometersLeft), "date": .text($0.entry.nextDate.map(Arguments.day)), "km": .whole($0.entry.nextKm)] })
        case "service add":
            let kinds: [ServiceKind] = [.engine, .brakes, .tyres, .electric, .inspection, .body, .other]
            var entry = Intervention(title: a.text("title")!, kind: a.text("kind").flatMap(Command.services.firstIndex).map { kinds[$0] } ?? .other, date: try past(a, "date") ?? .now)
            entry.odometer = try distance(a, "km")
            entry.cost = a.money("cost")
            entry.workshop = a.text("workshop") ?? ""
            entry.notes = a.text("notes") ?? ""
            entry.nextDate = a.day("next-date")
            entry.nextKm = try distance(a, "next-km")
            var log = w.service.log
            log.record(entry)
            try await w.service.save(log)
            return line(entry)
        case "service meter":
            let km = try distance(a, "km")!, date = try past(a, "date") ?? .now
            guard !w.service.log.inconsistent(km: km, on: date) else { throw Refusal(.failed, "Ce kilométrage contredit un autre relevé.", hint: "golfiv service list") }
            var log = w.service.log
            log.readings.append(MeterReading(date: date, km: km))
            try await w.service.save(log)
            return ["km": .whole(km), "date": .string(Arguments.day(date))]
        default: throw Refusal(.usage, "« \(name) » n’est pas branchée.")
        }
    }

    // MARK: Finding

    private func repair(_ id: String?) throws -> Repair { try find(id, in: w.repairs, "Réparation", "repair list --all") }
    private func article(_ id: String?) throws -> Article { try find(id, in: w.stock, "Pièce", "part list") }
    private func order(_ id: String?) throws -> Order { try find(id, in: w.orders, "Commande", "order list --all") }
    /// A page about something that disappears is left first.
    private func leave(_ gone: (Place) -> Bool) { if w.path.contains(where: gone) { w.path = [.repairs] } }

    // MARK: Filling. An absent field stays as it was, an empty one is erased.

    private func distance(_ a: Arguments, _ name: String) throws -> Int? {
        guard let km = a.whole(name) else { return nil }
        guard ServiceInput.mileageRange.contains(km) else { throw Refusal(.usage, "« \(name) » attend un kilométrage entre 0 et 9 999 999.") }
        return km
    }
    private func past(_ a: Arguments, _ name: String) throws -> Date? {
        guard let date = a.day(name) else { return nil }
        guard Calendar.current.startOfDay(for: date) <= .now else { throw Refusal(.usage, "« \(name) » est dans le futur.") }
        return min(date, .now)
    }
    private func fill(_ item: inout Repair, _ a: Arguments) throws {
        if let title = a.text("title") { item.title = title.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let kind = a.text("kind").flatMap(Repair.Kind.init) { item.kind = kind }
        if let text = a.text("zone") {
            let found = Zone.search(text)
            guard let zone = Zone(rawValue: text) ?? (found.count == 1 ? found[0] : nil) else {
                throw Refusal(.missing, found.isEmpty ? "Aucun endroit sous le nom « \(text) »." : "« \(text) » peut être : " + found.map(\.rawValue).joined(separator: ", ") + ".", hint: "golfiv zone search")
            }
            item.zone = zone
        }
        if let rank = a.text("urgency").flatMap(Command.urgencies.firstIndex) { item.urgency = Urgency(rawValue: rank)! }
        if a.has("notes") { item.notes = a.text("notes") ?? "" }
        if a.has("planned") { item.planned = a.day("planned") }
    }
    private func fill(_ part: inout Article, _ a: Arguments) throws {
        if let name = a.text("name") { part.name = name.trimmingCharacters(in: .whitespacesAndNewlines) }
        if a.has("reference") { part.reference = a.text("reference") ?? "" }
        if a.has("price") { part.price = a.money("price") }
        if a.has("quantity") {
            guard let count = a.whole("quantity"), (1...99).contains(count) else { throw Refusal(.usage, "« quantity » va de 1 à 99.") }
            part.quantity = count
        }
        if a.has("link") {
            let link = a.text("link").flatMap(webAddress)
            guard link != nil || a.text("link") == nil else { throw Refusal(.usage, "« link » attend l’adresse d’une page web.") }
            part.link = link?.absoluteString
        }
        if a.has("repair") { part.repair = try a.text("repair").map { try repair($0).id } }
    }
    private func fill(_ order: inout Order, _ a: Arguments) throws {
        if a.has("supplier") { order.supplier = a.text("supplier") ?? "" }
        if a.has("number") { order.number = a.text("number") ?? "" }
        if a.has("tracking") { order.tracking = a.text("tracking") ?? "" }
        if a.has("shipping") { order.shipping = a.money("shipping") }
        if a.has("expected") { order.expected = a.day("expected") }
        if let date = try past(a, "date") { order.date = date }
    }

    // MARK: Writing

    private func keep(_ item: Repair) throws -> JSON {
        try edit { book in book.repairs.firstIndex { $0.id == item.id }.map { book.repairs[$0] = item } }
        return whole(item)
    }
    /// A part and, when it is already bought, the order it came with.
    private func put(_ part: Article, _ a: Arguments) throws -> JSON {
        let known = w.book.articles.first { $0.id == part.id }, now = known.map(w.book.stage) ?? .toOrder
        let written = ["supplier", "number", "date", "expected", "shipping", "tracking"].contains { a.has($0) }
        let wanted = a.text("stage").flatMap(Command.stages.firstIndex).flatMap(ArticleStage.init) ?? (a.text("order") != nil || written && part.order == nil ? .ordered : now)
        if now == .fitted {
            guard wanted == .fitted, !written, !a.has("order") else { throw Refusal(.failed, "Cette pièce est montée. Rouvre d’abord sa réparation.") }
            try edit { book in book.articles.firstIndex { $0.id == part.id }.map { book.articles[$0] = part } }
            return line(part)
        }
        var fresh: Order?, standing = RepairBook.Standing.toOrder
        if a.text("order") != nil, written { throw Refusal(.usage, "Choisis --order, ou les champs d’une nouvelle commande, pas les deux.") }
        switch wanted {
        case .ordered:
            if let id = a.text("order") { standing = .ordered(try order(id).id) }
            else if let old = part.order {
                guard !written else { throw Refusal(.usage, "Cette pièce est déjà dans une commande.", hint: "golfiv order edit " + short(old)) }
                standing = .ordered(old)
            } else {
                var order = Order()
                try fill(&order, a)
                fresh = order
                standing = .ordered(order.id)
            }
        case .received, .fitted: standing = .received
        case .toOrder: standing = .toOrder
        }
        if fresh == nil, written { throw Refusal(.usage, "Ces champs décrivent une commande : ajoute --stage ordered.") }
        try edit { book in
            if let fresh { book.orders.append(fresh) }
            book.put(part, standing)
        }
        return line(w.book.articles.first { $0.id == part.id } ?? part)
    }
    private func finish(_ item: Repair, _ a: Arguments) async throws -> JSON {
        guard item.done == nil else { throw Refusal(.failed, "Cette réparation est déjà faite.") }
        try navigable()
        let parts = w.book.articles(of: item.id).filter { $0.fitted == nil }
        let fitted = a.has("fitted") ? try a.list("fitted").map { try find($0, in: parts, "Pièce de cette réparation", "repair show " + short(item.id)) } : parts.filter { w.book.stage($0) == .received }
        let km = try distance(a, "km"), date = try past(a, "date") ?? .now
        if let km, w.service.log.inconsistent(km: km, on: date) { throw Refusal(.failed, "Ce kilométrage contredit un autre relevé.", hint: "golfiv service list") }
        await w.finish(item.id, .init(date: date, km: km, workshop: a.text("workshop") ?? "", note: a.text("note") ?? "", labour: a.money("labour")), fitting: Set(fitted.map(\.id)))
        let next = try repair(item.id.uuidString)
        guard next.done != nil else { throw Refusal(.failed, reason()) }
        return whole(next)
    }

    // MARK: Telling

    private func line(_ item: Repair) -> JSON {
        ["id": .string(short(item.id)), "title": .string(item.title), "stage": .string(w.book.stage(item).title), "kind": .string(item.kind.rawValue), "zone": .string(item.zone.rawValue), "urgency": .string(urgency(item.urgency)),
         "created": .string(Arguments.day(item.created)), "planned": .text(item.planned.map(Arguments.day)), "cost": .money(w.book.cost(of: item)), "code": .text(item.code.map { Fault($0, 0).label }), "demo": item.demo ? true : .null]
    }
    private func whole(_ item: Repair) -> JSON {
        line(item) + [
            "notes": .text(item.notes), "steps": .some(item.steps.map { ["text": .string($0.text), "done": .bool($0.done)] }), "parts": .some(w.book.articles(of: item.id).map { line($0) }),
            "readings": .some(item.sightings.map { ["date": .string(Arguments.day($0.date)), "found": .bool($0.found), "report": .string(short($0.report))] }),
            "done": item.done.map { ["date": .string(Arguments.day($0.date)), "km": .whole($0.km), "workshop": .text($0.workshop), "note": .text($0.note), "labour": .money($0.labour)] } ?? .null,
        ]
    }
    private func line(_ part: Article) -> JSON {
        ["id": .string(short(part.id)), "name": .string(part.name), "stage": .string(Command.stages[w.book.stage(part).rawValue]), "reference": .text(part.reference), "quantity": part.quantity > 1 ? .whole(part.quantity) : .null,
         "price": .money(part.price), "link": .text(part.link), "repair": .text(part.repair.map(short)), "order": .text(part.order.map(short)), "received": .text(part.received.map(Arguments.day))]
    }
    private func line(_ order: Order) -> JSON {
        ["id": .string(short(order.id)), "supplier": .text(order.supplier), "number": .text(order.number), "date": .string(Arguments.day(order.date)), "expected": .text(order.expected.map(Arguments.day)), "arrived": .bool(w.book.arrived(order)),
         "tracking": .text(order.tracking), "trackingPage": .text(order.parcel?.absoluteString), "shipping": .money(order.shipping), "total": .money(w.book.total(of: order)), "parts": .array(w.book.articles(in: order.id).map { line($0) })]
    }
    private func line(_ entry: Intervention) -> JSON {
        ["id": .string(short(entry.id)), "date": .string(Arguments.day(entry.date)), "title": .string(entry.title), "kind": .string(entry.kind.rawValue), "km": .whole(entry.odometer), "cost": .money(entry.cost), "workshop": .text(entry.workshop), "notes": .text(entry.notes),
         "nextDate": .text(entry.nextDate.map(Arguments.day)), "nextKm": .whole(entry.nextKm)]
    }
}
