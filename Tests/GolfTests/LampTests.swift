import Foundation
import GolfCore
import Testing

@Test func physicalLampsCanBeDrivenIndependently() throws {
    let outputs = Lamp.allCases
    #expect(outputs.count == 22)
    #expect(Set(outputs.map(\.mesh)).count == outputs.count)
    for lamp in outputs {
        var twin = Twin()
        #expect(twin.command("lamp." + lamp.id, "on") == true)
        #expect(outputs.filter { $0.state(in: twin) == .steady } == [lamp])
        let data = try JSONEncoder().encode(twin)
        #expect(try JSONDecoder().decode(Twin.self, from: data) == twin)
        #expect(twin.command("lamp." + lamp.id, "auto") == true)
        #expect(twin == Twin())
    }
}

@Test func localOverridesRestoreUnderlyingSignals() {
    var car = Twin()
    car.brakes = true
    car.rearFog = true
    car.signal = .left
    func ids(_ state: Lamp.State) -> Set<String> {
        Set(Lamp.allCases.filter { $0.state(in: car) == state }.map(\.id))
    }
    #expect(ids(.steady) == ["left.brake", "right.brake", "centre.brake", "left.rearFog"])
    #expect(ids(.flashing) == ["left.repeater", "left.frontIndicator", "left.rearIndicator"])
    #expect(car.command("lamp.centre.brake", "off") == true)
    #expect(!ids(.steady).contains("centre.brake"))
    #expect(car.command("lamp.all", "off") == true)
    #expect(ids(.off).count == 22)
    #expect(car.command("lamp.all", "on") == true)
    #expect(ids(.steady).count == 22)
    #expect(car.command("lamp.all", "auto") == true)
    #expect(ids(.flashing).count == 3)
    car.signal = .off
    car.brakes = false
    car.rearFog = false
    car.confirmation = true
    #expect(ids(.flashing).isEmpty)
    #expect(ids(.steady).count == 6)
    car.confirmation = false
    car.beam = .high
    #expect(ids(.steady).count == 8)
    car.beam = .parking
    #expect(ids(.steady) == ["left.tail", "left.position", "right.tail", "right.position"])
}

@Test func badLampCommandsNeverAffectState() {
    var car = Twin()
    car.signal = .hazard
    let baseline = car
    for (key, value) in [
        ("lamp.left.dipped", "high"), ("lamp.centre.tail", "on"),
        ("lamp.right.rearFog", "on"), ("lamp.", "off"), ("lamp.left.Reverse", "off"),
        ("lamp.all", "invalid"), ("lamp.all.brake", "auto"), ("lamp..brake", "on"),
    ] {
        #expect(car.command(key, value) == false)
        #expect(car == baseline)
    }
    #expect(car.command("driverOnly", "on") == true)
    #expect(car.locked && car.driverOnly)
    #expect(car.command("locked", "off") == true)
    #expect(!car.locked && !car.driverOnly)
}
