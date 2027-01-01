import Foundation
import GolfCore
import Testing

@Test func fitmentAndGlazing() throws {
    var car = Configuration()
    car.glazing.rear = 75
    car.glazing.hatch = 75
    let encoder = JSONEncoder()
    let archive = try encoder.encode(car)
    #expect(!String(decoding: archive, as: UTF8.self).contains("mounting"))
    var restored = try JSONDecoder().decode(Configuration.self, from: archive)
    #expect(restored.glazing.rear == 75 && restored.glazing.hatch == 75)
    #expect(restored.glazing.front == 16 && restored.fitment == Fitment())
    restored.glazing.hatch = 91
    restored.glazing.rear = 54
    restored.fitment.front = 12
    restored.fitment.rear = 16
    restored.fitment.alternate = true
    restored.rims = .aristo
    let second = try JSONDecoder().decode(Configuration.self, from: encoder.encode(restored))
    #expect(restored == second)
    #expect(second.tyre.label == "215/40 R18")
    #expect(second.fitment.effectiveET(.aristo, frontAxle: true) == 26)
    #expect(second.fitment.outerLip(.aristo, frontAxle: false) == 35.05)
    #expect(second.isValid)
    restored.glazing.front = 98
    #expect(!restored.isValid)
}

@Test func rimCoordinates() {
    var car = Configuration()
    #expect(car.tyre.diameter == 634.5)
    var labels = Set<String>()
    for rim in Configuration.Rims.allCases {
        car.rims = rim
        for alt in [true, false] {
            car.fitment.alternate = alt
            labels.insert(car.tyre.label)
        }
    }
    #expect(labels.count == 8)
    car.rims = .six
    #expect(car.fitment.shift(.six, frontAxle: false) == 0)
    car.fitment.et = 40
    car.fitment.rear = 8
    #expect(car.fitment.shift(.six, frontAxle: false) == 10)
    #expect(car.fitment.shift(.six, frontAxle: true) == 2)
    car.fitment.front = -1
    #expect(!car.isValid)
    car.fitment.front = 26
    #expect(!car.isValid)
    car.fitment.et = 95
    car.fitment.front = 1
    #expect(!car.isValid)
}

@Test func doorCommandsAreBounded() throws {
    var twin = Twin()
    #expect(twin.command("door.fl", "49") == true)
    #expect(twin.command("door.fr", "360") == false)
    #expect(twin.command("door.rl", "-7") == false)
    #expect(twin.command("door.hood", "20") == false)
    #expect(twin[.fl] == 49 && twin[.fr] == 0)
    twin[.rr] = 100
    #expect(twin[.rr] == Door.rr.limit)
    let copy = try JSONDecoder().decode(Twin.self, from: JSONEncoder().encode(twin))
    #expect(copy == twin)
    twin[.fl] = 0
    twin[.rr] = 0
    #expect(twin == Twin())
}

@Test func roofAerialVariants() throws {
    let baseline = Configuration()
    var c = baseline
    #expect(c.visible.contains("AerialLong") && c.visible.contains("Aerial"))
    c.shortMast = true
    #expect(!c.visible.contains("AerialLong") && c.visible.contains("AerialShort"))
    c.aerial = false
    #expect(c.visible.allSatisfy { !$0.hasPrefix("Aerial") })
}
