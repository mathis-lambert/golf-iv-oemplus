import Foundation
import GolfCore
import Testing

private func day(_ offset: Double) -> Date { Date(timeIntervalSince1970: 1_760_000_000 + offset * 86_400) }

@Test func aRepairFollowsItsArticles() {
    var book = RepairBook()
    let repair = Repair(title: "Durite de turbo", created: day(0))
    book.repairs = [repair]
    #expect(book.stage(repair) == .declared && book.cost(of: repair) == nil)
    var order = Order(supplier: "Oscaro", date: day(1))
    order.shipping = 9
    let hose = Article(name: "Durite", price: 40, repair: repair.id), clip = Article(name: "Collier", quantity: 2, price: 3, repair: repair.id)
    let other = Article(name: "Filtre", price: 10)
    book.articles = [hose, clip, other]
    #expect(book.stage(repair) == .toOrder)
    book.orders = [order]
    for index in book.articles.indices { book.articles[index].order = order.id }
    #expect(book.stage(repair) == .waiting && !book.arrived(order))
    // Two lines out of three carry two thirds of the shipping.
    #expect(book.cost(of: repair) == 52 && book.total(of: order) == 65)
    book.receive(order: order.id, on: day(3))
    #expect(book.stage(repair) == .ready && book.arrived(order))
    book.complete(repair.id, .init(date: day(4), labour: 30), fitting: [hose.id])
    #expect(book.stage(book.repairs[0]) == .closed)
    // The clip that was not used goes back to the shelf.
    #expect(book.articles.first { $0.id == clip.id }?.repair == nil && book.stage(book.articles[0]) == .fitted)
    book.undo(repair.id)
    #expect(book.repairs[0].done == nil && book.stage(book.articles[0]) == .received)
}

@Test func cancellingAnOrderKeepsWhatArrived() throws {
    var book = RepairBook()
    let order = Order(supplier: "A")
    var here = Article(name: "Reçu"), away = Article(name: "En route")
    here.order = order.id; here.received = day(1); away.order = order.id
    book.orders = [order]; book.articles = [here, away]
    book.cancel(order: order.id)
    #expect(book.orders.isEmpty && book.stage(book.articles[0]) == .received && book.stage(book.articles[1]) == .toOrder)
    try book.check()
    book.articles[0].repair = UUID()
    #expect(throws: (any Error).self) { try book.check() }
}

@Test func aSecondAttemptOnlyCostsItself() {
    var book = RepairBook()
    let repair = Repair(title: "Turbo", kind: .code, code: 17_965, module: "01", created: day(0))
    book.repairs = [repair]
    book.articles = [Article(name: "Durite", price: 100, repair: repair.id)]
    book.complete(repair.id, .init(date: day(1), labour: 50), fitting: [book.articles[0].id])
    #expect(book.lastCost(of: book.repairs[0]) == 150)
    book.resume(repair.id)
    book.complete(repair.id, .init(date: day(3), labour: 20), fitting: [])
    #expect(book.lastCost(of: book.repairs[0]) == 20 && book.cost(of: book.repairs[0]) == 170)
}

@Test func onlyARealReadingClosesAFault() {
    var book = RepairBook()
    let fault = Fault(17_965, 27), repair = Repair(title: "Turbo", kind: .code, code: 17_965, module: "01", created: day(0))
    book.repairs = [repair]
    book.complete(repair.id, .init(date: day(2)), fitting: [])
    #expect(book.stage(book.repairs[0]) == .toCheck)
    func read(_ time: Double, _ faults: [Fault], erased: Bool = false, module: Module = .engine) {
        book.observe(.init(report: UUID(), date: day(time), module: module, faults: faults, erased: erased), demo: false)
    }
    read(3, [], erased: true)
    read(3, [], module: .abs)
    #expect(book.stage(book.repairs[0]) == .toCheck)
    // The old fault is still in memory: nobody erased it.
    read(2.5, [fault])
    #expect(book.stage(book.repairs[0]) == .toCheck)
    read(4, [])
    #expect(book.stage(book.repairs[0]) == .closed)
    read(5, [fault])
    #expect(book.stage(book.repairs[0]) == .returned)
    book.resume(repair.id)
    #expect(book.repairs[0].earlier.count == 1 && book.stage(book.repairs[0]).open)
    // The demonstration car never touches the real one.
    let before = book
    book.observe(.init(report: UUID(), date: day(6), module: .engine, faults: []), demo: true)
    #expect(book == before)
}

@Test func theStateOfTheCarFollowsReadingsAndRepairs() {
    var book = RepairBook()
    let turbo = Fault(17_965, 27), door = Fault(928, 27), odd = Fault(18_020, 35)
    var memories = [
        FaultMemory(report: UUID(), date: day(0), module: .engine, faults: [turbo, odd]),
        FaultMemory(report: UUID(), date: day(0), module: .comfort, faults: [door]),
    ]
    #expect(CarState(book: book, memories: memories, demo: false).items.count == 3)
    memories.append(.init(report: UUID(), date: day(1), module: .engine, faults: [turbo]))
    #expect(CarState(book: book, memories: memories, demo: false).items.map(\.title) == [turbo.title, door.title])
    let repair = Repair(title: "Refaire le turbo", kind: .code, zone: .turbo, code: turbo.code, module: "01", created: day(1))
    book.repairs = [repair]
    #expect(CarState(book: book, memories: memories, demo: false).items.map(\.title) == ["Refaire le turbo", door.title])
    book.complete(repair.id, .init(date: day(2)), fitting: [])
    #expect(CarState(book: book, memories: memories, demo: false).items.map(\.title) == [door.title])
    memories.append(.init(report: UUID(), date: day(3), module: .engine, faults: [turbo]))
    for memory in memories { book.observe(memory, demo: false) }
    #expect(CarState(book: book, memories: memories, demo: false).items.count == 2)
}

@Test func theCatalogueIsComplete() {
    #expect(FaultEntry.catalog.count > 1_600)
    for (code, entry) in FaultEntry.catalog { #expect(!entry.title.isEmpty && !entry.checks.isEmpty && !entry.meaning.contains("'"), "\(code)") }
    #expect(Fault(17_965, 28).symptom == "Court-circuit au plus" && Fault(17_965, 35).symptom == nil)
    #expect(Fault(1, 0).entry != nil && FaultEntry.catalog.values.contains { $0.urgency == .stop })
}

@Test func everyManualReadsAndNamesOnlyItsOwnEngine() throws {
    #expect(UnitLabels.all.count == 32)
    #expect(Set(UnitLabels.all.map(\.id)).count == 32)
    for item in UnitLabels.all {
        #expect(Module.allCases.contains(where: item.covers), "\(item.id)")
        #expect(Set(item.groups.map(\.number)).count == item.groups.count, "\(item.id)")
        for group in item.groups { #expect((0...255).contains(group.number) && (1...(group.number == 0 ? 10 : 8)).contains(group.fields.count), "\(item.id) \(group.number)") }
        for channel in item.channels {
            let module = try #require(Module.allCases.first(where: item.covers))
            #expect(!module.protects(channel: channel.number), "\(item.id) canal \(channel.number)")
        }
        #expect(!item.logins.contains { [12_233, 13_861].contains($0.code) })
    }
    #expect(UnitLabels.candidates(UnitLabels.all, for: .engine, engine: "ARL", identity: "").first?.id == "edc15p")
    #expect(UnitLabels.candidates(UnitLabels.all, for: .engine, engine: "ZZZ", identity: "").isEmpty)
    #expect(UnitLabels.candidates(UnitLabels.all, for: .engine, engine: "AVU", identity: "06A 906 033 T").first?.id == "simos-16-8v")
    // The brakes, the airbags and the immobiliser are never written.
    for module in [Module.abs, .airbags, .immobilizer] { #expect(module.allowed.isDisjoint(with: [.basic, .coding, .adaptation, .login])) }
}

@Test func everyEngineWithAManualHasItsChecks() {
    for item in UnitLabels.all where item.covers(.engine) {
        let diesel = item.id.hasPrefix("edc"), list = Analysis.range(for: item, diesel: diesel)
        #expect(!list.isEmpty, "\(item.id)")
        #expect(Set(list.map(\.id)).count == list.count)
        for check in list {
            #expect(check.pair.allSatisfy(check.fields.indices.contains))
            #expect(!check.moving || check.steps[0].contains("passager"))
        }
        if !diesel { #expect(!list.contains { $0.id == "boost" } || item.id.hasSuffix("18t"), "\(item.id)") }
    }
}
