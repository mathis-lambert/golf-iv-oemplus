import Foundation

/// How soon the owner has to act.
public enum Urgency: Int, Codable, CaseIterable, Comparable, Sendable {
    case watch, soon, stop
    public static func < (a: Urgency, b: Urgency) -> Bool { a.rawValue < b.rawValue }
    public var title: String {
        switch self {
        case .watch: "À surveiller"
        case .soon: "À réparer"
        case .stop: "Ne pas rouler"
        }
    }
    public var advice: String {
        switch self {
        case .watch: "La voiture reste utilisable. À traiter quand tu en as l’occasion."
        case .soon: "Roule avec prudence et répare sans tarder."
        case .stop: "Arrête-toi dès que possible et ne reprends pas la route avant d’avoir contrôlé."
        }
    }
}

/// Something wrong with the car, or a change the owner wants, from the day it is noticed to the day it is checked.
public struct Repair: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case damage, trouble, code, upgrade
        public var title: String {
            switch self {
            case .damage: "Pièce cassée ou usée"
            case .trouble: "Panne ou symptôme"
            case .code: "Défaut lu"
            case .upgrade: "Amélioration"
            }
        }
    }
    public struct Step: Codable, Equatable, Identifiable, Sendable {
        public var id = UUID()
        public var text: String
        public var done = false
        public init(_ text: String) { self.text = text }
    }
    /// What a reading said about the fault.
    public struct Sighting: Codable, Equatable, Sendable {
        public let report: UUID
        public let date: Date
        public let found: Bool
        public let sporadic: Bool
        /// Read right after the memory was emptied: the start of a clean page, not a proof of repair.
        public var erased: Bool?
    }

    public struct Done: Codable, Equatable, Sendable {
        public var date: Date
        public var km: Int?
        public var workshop: String
        public var note: String
        /// Labour. Parts carry their own price.
        public var labour: Decimal?
        /// Line of the service book.
        public var entry: UUID?
        public init(date: Date = .now, km: Int? = nil, workshop: String = "", note: String = "", labour: Decimal? = nil, entry: UUID? = nil) {
            self.date = date
            self.km = km
            self.workshop = workshop
            self.note = note
            self.labour = labour
            self.entry = entry
        }
    }

    public let id: UUID
    public var created: Date
    public var title: String
    public var kind: Kind
    public var zone: Zone
    public var urgency: Urgency
    public var notes = ""
    public var planned: Date?
    public var steps = [Step]()
    /// Fault behind the repair, with the control unit that reported it.
    public var code: Int?
    public var module: String?
    public var sightings = [Sighting]()
    public var done: Done?
    /// Earlier attempts, after which the trouble came back.
    public var earlier = [Done]()
    public var removedAt: Date?
    /// Found on the demonstration car.
    public let demo: Bool

    public init(
        title: String = "", kind: Kind = .damage, zone: Zone = .engine, urgency: Urgency = .soon, code: Int? = nil,
        module: String? = nil, demo: Bool = false, created: Date = .now
    ) {
        id = UUID()
        self.created = created
        self.title = title
        self.kind = kind
        self.zone = zone
        self.urgency = urgency
        self.code = code
        self.module = module
        self.demo = demo
    }
}

/// One article to buy, on its way, or in the garage.
public struct Article: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var reference: String
    public var quantity: Int
    /// Price of one.
    public var price: Decimal?
    public var repair: UUID?
    public var order: UUID?
    public var received: Date?
    public var fitted: Date?
    /// Page of the shop.
    public var link: String?
    public init(name: String = "", reference: String = "", quantity: Int = 1, price: Decimal? = nil, repair: UUID? = nil) {
        id = UUID()
        self.name = name
        self.reference = reference
        self.quantity = quantity
        self.price = price
        self.repair = repair
    }
    public var total: Decimal? { price.map { $0 * Decimal(quantity) } }
}

public struct Order: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var supplier: String
    public var number: String
    public var date: Date
    public var expected: Date?
    public var shipping: Decimal?
    public var tracking: String
    public init(supplier: String = "", number: String = "", date: Date = .now, expected: Date? = nil, shipping: Decimal? = nil, tracking: String = "") {
        id = UUID()
        self.supplier = supplier
        self.number = number
        self.date = date
        self.expected = expected
        self.shipping = shipping
        self.tracking = tracking
    }
}

public enum RepairStage: Int, CaseIterable, Comparable, Sendable {
    /// The fault came back after the repair.
    case returned
    case declared, toOrder, waiting, ready, planned
    /// Done, but no reading has confirmed it yet.
    case toCheck
    case closed
    public static func < (a: RepairStage, b: RepairStage) -> Bool { a.rawValue < b.rawValue }
    public var title: String {
        switch self {
        case .returned: "Revenu"
        case .declared: "À planifier"
        case .toOrder: "Pièces à commander"
        case .waiting: "Pièces en route"
        case .ready: "Prête à faire"
        case .planned: "Planifiée"
        case .toCheck: "Faite, à vérifier"
        case .closed: "Terminée"
        }
    }
    public var open: Bool { self < .toCheck }
}

public enum ArticleStage: Int, Sendable { case toOrder, ordered, received, fitted
    public var title: String {
        switch self {
        case .toOrder: "À commander"
        case .ordered: "Commandée"
        case .received: "Reçue"
        case .fitted: "Montée"
        }
    }
}

public struct RepairBook: Codable, Equatable, Sendable {
    public var repairs = [Repair]()
    public var articles = [Article]()
    public var orders = [Order]()
    public init() {}

    /// What the owner declares is always about the real car. The demonstration adds its own faults while it runs.
    public func active(demo: Bool) -> [Repair] { repairs.filter { $0.removedAt == nil && ($0.demo == false || demo) } }
    public func articles(of repair: UUID) -> [Article] { articles.filter { $0.repair == repair } }
    public func articles(in order: UUID) -> [Article] { articles.filter { $0.order == order } }

    public func stage(_ part: Article) -> ArticleStage {
        if part.fitted != nil { return .fitted }
        if part.received != nil { return .received }
        return part.order == nil ? .toOrder : .ordered
    }

    public func stage(_ repair: Repair) -> RepairStage {
        if let done = repair.done {
            guard repair.code != nil else { return .closed }
            let since = repair.sightings.filter { $0.date > done.date }.sorted { $0.date < $1.date }
            guard let last = since.last(where: { $0.found || $0.erased != true }) else { return .toCheck }
            if !last.found { return .closed }
            // A fault stays in memory until it is erased. It came back only if a clean memory shows it again.
            return last.erased == true || since.contains { !$0.found && $0.date < last.date } ? .returned : .toCheck
        }
        let stages = articles(of: repair.id).map(stage).filter { $0 != .fitted }
        if stages.contains(.toOrder) { return .toOrder }
        if stages.contains(.ordered) { return .waiting }
        if repair.planned != nil { return .planned }
        return stages.isEmpty ? .declared : .ready
    }

    /// Parts, their share of the shipping, and labour.
    public func cost(of repair: Repair) -> Decimal? {
        cost(articles(of: repair.id), ([repair.done].compactMap(\.self) + repair.earlier).compactMap(\.labour))
    }
    /// The last attempt alone, for its own line in the service book.
    public func lastCost(of repair: Repair) -> Decimal? {
        guard let done = repair.done else { return nil }
        return cost(articles(of: repair.id).filter { $0.fitted == done.date }, [done.labour].compactMap(\.self))
    }
    private func cost(_ mine: [Article], _ labour: [Decimal]) -> Decimal? {
        let ids = Set(mine.map(\.id))
        var sum = mine.compactMap(\.total).reduce(0, +) + labour.reduce(0, +)
        for order in orders {
            let all = articles(in: order.id), share = all.filter { ids.contains($0.id) }.count
            if let shipping = order.shipping, share > 0 { sum += shipping * Decimal(share) / Decimal(all.count) }
        }
        var rounded = Decimal(), exact = sum
        NSDecimalRound(&rounded, &exact, 2, .plain)
        return mine.contains { $0.price != nil } || !labour.isEmpty ? rounded : nil
    }
    public func total(of order: Order) -> Decimal? {
        let prices = articles(in: order.id).compactMap(\.total)
        return prices.isEmpty && order.shipping == nil ? nil : prices.reduce(0, +) + (order.shipping ?? 0)
    }
    public func arrived(_ order: Order) -> Bool { let list = articles(in: order.id); return !list.isEmpty && list.allSatisfy { $0.received != nil } }

    /// Repair already opened for this fault. A closed one is reopened by the reading itself.
    public func repair(for code: Int, module: String, demo: Bool) -> Repair? {
        active(demo: demo).filter { $0.demo == demo && $0.code == code && $0.module == module }.max { $0.created < $1.created }
    }

    /// Every reading of a control unit confirms, or not, the faults followed there.
    public mutating func observe(_ memory: FaultMemory, demo: Bool) {
        for index in repairs.indices where repairs[index].demo == demo && repairs[index].removedAt == nil && repairs[index].module == memory.module.id {
            guard let code = repairs[index].code, !repairs[index].sightings.contains(where: { $0.report == memory.report }) else { continue }
            let hit = memory.faults.first { $0.code == code }
            // Silence proves nothing from a reading that cannot carry this code.
            guard hit != nil || !memory.generic || Fault(code, 0).generic else { continue }
            repairs[index].sightings.append(.init(report: memory.report, date: memory.date, found: hit != nil, sporadic: hit?.sporadic ?? false, erased: memory.erased ? true : nil))
        }
    }

    /// Closes a repair. Articles left aside go back to the shelf, those never ordered are no longer needed.
    public mutating func complete(_ id: UUID, _ done: Repair.Done, fitting: Set<UUID>) {
        guard let index = repairs.firstIndex(where: { $0.id == id }) else { return }
        repairs[index].done = done
        for part in articles.indices where articles[part].repair == id && articles[part].fitted == nil {
            if fitting.contains(articles[part].id) {
                articles[part].fitted = done.date
                articles[part].received = articles[part].received ?? done.date
            } else if !repairs[index].demo, articles[part].order != nil || articles[part].received != nil { articles[part].repair = nil }
        }
        articles.removeAll { $0.repair == id && $0.fitted == nil }
    }
    /// The trouble came back: the earlier attempt stays in the story.
    public mutating func resume(_ id: UUID) {
        guard let index = repairs.firstIndex(where: { $0.id == id }), let done = repairs[index].done else { return }
        repairs[index].earlier.append(done)
        repairs[index].done = nil
        repairs[index].planned = nil
    }
    /// Marked as done by mistake.
    public mutating func undo(_ id: UUID) {
        guard let index = repairs.firstIndex(where: { $0.id == id }), let done = repairs[index].done else { return }
        repairs[index].done = nil
        for part in articles.indices where articles[part].repair == id && articles[part].fitted == done.date { articles[part].fitted = nil }
    }

    /// Where a part stands, as its owner says it.
    public enum Standing: Equatable, Sendable { case toOrder, ordered(UUID), received }
    /// Adds a part or corrects it. An order left without any part goes away with the last one.
    public mutating func put(_ part: Article, _ standing: Standing, on date: Date = .now) {
        var part = part
        let before = articles.first { $0.id == part.id }?.order
        switch standing {
        case .toOrder: (part.order, part.received) = (nil, nil)
        case .ordered(let order): (part.order, part.received) = (order, nil)
        case .received: part.received = part.received ?? date
        }
        if let index = articles.firstIndex(where: { $0.id == part.id }) { articles[index] = part } else { articles.append(part) }
        if let before, before != part.order { tidy(before) }
    }
    public mutating func remove(article id: UUID) {
        let order = articles.first { $0.id == id }?.order
        articles.removeAll { $0.id == id }
        if let order { tidy(order) }
    }
    private mutating func tidy(_ order: UUID) { if articles(in: order).isEmpty { orders.removeAll { $0.id == order } } }

    public mutating func receive(order id: UUID, on date: Date = .now) {
        for index in articles.indices where articles[index].order == id && articles[index].received == nil { articles[index].received = date }
    }
    /// What had not arrived goes back to the list of things to buy.
    public mutating func cancel(order id: UUID) {
        orders.removeAll { $0.id == id }
        for index in articles.indices where articles[index].order == id { articles[index].order = nil }
    }
    public mutating func remove(repair id: UUID) {
        guard let index = repairs.firstIndex(where: { $0.id == id }) else { return }
        repairs[index].removedAt = .now
        // A part already bought stays in the garage, without a repair.
        articles.removeAll { $0.repair == id && (repairs[index].demo || $0.order == nil && $0.received == nil) }
        for index in articles.indices where articles[index].repair == id { articles[index].repair = nil }
    }

    /// Read back from the disk or from a backup.
    public func check() throws {
        let repairIDs = Set(repairs.map(\.id)), orderIDs = Set(orders.map(\.id))
        guard repairIDs.count == repairs.count, orderIDs.count == orders.count, Set(articles.map(\.id)).count == articles.count,
            articles.allSatisfy({ part in
                (1...999).contains(part.quantity) && !part.name.trimmingCharacters(in: .whitespaces).isEmpty && (part.price ?? 0) >= 0 && part.repair.map(repairIDs.contains) != false
                    && part.order.map(orderIDs.contains) != false
            }),
            repairs.allSatisfy({ !$0.title.trimmingCharacters(in: .whitespaces).isEmpty })
        else { throw WorkshopArchive.Failure.invalid("reparations.json") }
    }
}

/// Fault memory of one control unit, as one report kept it.
public struct FaultMemory: Sendable {
    public let report: UUID
    public let date: Date
    public let module: Module
    public let faults: [Fault]
    /// Read with the public protocol, which only knows the emission codes.
    public let generic: Bool
    /// Read right after an erasure.
    public let erased: Bool
    public init(report: UUID, date: Date, module: Module, faults: [Fault], generic: Bool = false, erased: Bool = false) {
        self.report = report
        self.date = date
        self.module = module
        self.faults = faults
        self.generic = generic
        self.erased = erased
    }
}

/// The car as it is known today: what the owner follows and what the control units said last.
public struct CarState: Sendable {
    public struct Item: Identifiable, Sendable {
        public enum Source: Sendable { case repair(UUID), fault(Module, Fault, report: UUID) }
        public let source: Source
        public let title: String
        public let zone: Zone
        public let urgency: Urgency
        public let date: Date
        public var id: String {
            switch source {
            case .repair(let id): id.uuidString
            case .fault(let module, let fault, _): module.id + fault.text
            }
        }
    }
    public let items: [Item]
    /// Last time each control unit gave its memory.
    public let readings: [Module: Date]
    public var worst: Urgency? { items.map(\.urgency).max() }

    public init(book: RepairBook, memories: [FaultMemory], demo: Bool) {
        var present = [Module: [(fault: Fault, memory: FaultMemory)]](), dates = [Module: Date]()
        for memory in memories.sorted(by: { $0.date < $1.date }) {
            // The public protocol says nothing of the Volkswagen codes, they stay as they were.
            let kept = memory.generic ? (present[memory.module] ?? []).filter { !$0.fault.generic } : []
            present[memory.module] = kept + memory.faults.map { ($0, memory) }
            dates[memory.module] = memory.date
        }
        readings = dates
        var list = book.active(demo: demo).filter { book.stage($0).open && $0.kind != .upgrade }.map {
            Item(source: .repair($0.id), title: $0.title, zone: $0.zone, urgency: $0.urgency, date: $0.created)
        }
        for (module, faults) in present {
            for (fault, memory) in faults {
                // A followed fault is already there under its repair, or was repaired since this reading.
                if let followed = book.repair(for: fault.code, module: module.id, demo: demo),
                    book.stage(followed).open || followed.done.map({ $0.date >= memory.date }) ?? false { continue }
                list.append(Item(
                    source: .fault(module, fault, report: memory.report), title: fault.title, zone: fault.entry?.zone ?? module.zone,
                    urgency: fault.urgency, date: memory.date))
            }
        }
        items = list.sorted { ($1.urgency, $0.title) < ($0.urgency, $1.title) }
    }
}

extension Fault {
    /// Codes that the public protocol can carry.
    var generic: Bool { standard != nil || code > 0xFFFF }
    /// Nothing is certain from a code alone: an unknown one asks for a look, never for a tow truck.
    public var urgency: Urgency {
        let known = entry?.urgency ?? (standard == nil ? .watch : .soon)
        return sporadic ? min(known, .soon) : known
    }
}

/// Address of a web page typed by hand or pasted, with or without its beginning.
public func webAddress(_ text: String) -> URL? {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
    let whole = text.contains("://") ? text : "https://" + text
    guard let url = URL(string: whole), ["https", "http"].contains(url.scheme?.lowercased()), let host = url.host(), host.contains("."), !host.hasPrefix("."), !host.hasSuffix(".") else { return nil }
    return url
}

extension Order {
    /// Page that follows the parcel: the link pasted by the owner, or the carrier recognised by the shape of its number.
    public var parcel: URL? {
        if tracking.contains("/") { return webAddress(tracking) }
        let number = tracking.uppercased().filter { !$0.isWhitespace }
        if number.wholeMatch(of: /1Z[0-9A-Z]{16}/) != nil { return URL(string: "https://www.ups.com/track?tracknum=" + number) }
        if number.wholeMatch(of: /[0-9][A-Z][0-9]{11}|[A-Z]{2}[0-9]{9}FR/) != nil { return URL(string: "https://www.laposte.fr/outils/suivre-vos-envois?code=" + number) }
        return nil
    }
}
