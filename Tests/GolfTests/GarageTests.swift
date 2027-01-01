import Foundation
import GolfCore
import Testing

@Test func garageCatalogIntegrity() {
    #expect(Set(Finish.range.map(\.id)).count == Finish.range.count)
    #expect(Set(Finish.range.map(\.sales)).count == Finish.range.count)
    #expect(Finish.range.filter(\.inUKBrochure).count == 14)
    #expect(Finish.range.allSatisfy { (0...0xFFFFFF).contains($0.rgb) })
    #expect(Configuration.trims.count == Configuration.markets.count)
}

@Test func garageCatalogWarnings() {
    var config = Configuration()
    config.edition = "UK · V6 4MOTION"
    config.color = "LC3X"
    config.year = 2003
    #expect(config.warnings.count == 1)
    config.color = "LB5N"
    #expect(config.warnings.isEmpty)
    config.edition = "UK · GTI 150 bhp"
    config.textile = "RF · Sport gris"
    #expect(!config.warnings.isEmpty)
    #expect(config.isValid)  // A retrofit is allowed even if absent from the catalogue.
    config.edition = "UK · GTI"
    #expect(config.warnings.isEmpty)
}

@Test func garageReplacementAndRoundTrip() throws {
    var config = Configuration()
    config.setOption("Climatisation manuelle", enabled: true)
    config.setOption("Climatronic", enabled: true)
    config.setOption("Radio Gamma", enabled: true)
    config.setOption("Sony XAV-AX3005DB", enabled: true)
    #expect(config.options == ["Sony XAV-AX3005DB", "Climatronic"])
    let profile = BuildProfile("Projet", config)
    let bytes = try JSONEncoder().encode(profile)
    #expect(try JSONDecoder().decode(BuildProfile.self, from: bytes) == profile)
    config.options.insert("Équipement inconnu")
    #expect(!config.isValid)
    config.options = []
    config.color = "INVALID"
    #expect(!config.isValid)
}

@Test func garagePartSelection() {
    var config = Configuration()
    for five in [true, false] {
        config.five = five
        for sport in [true, false] {
            config.sport = sport
            for wheels in Configuration.Rims.allCases {
                config.rims = wheels
                #expect(config.visible.isSubset(of: Configuration.groups))
                #expect(config.visible.intersection(["Three", "Five"]).count == 1)
                #expect(config.visible.intersection(["Street", "Sport"]).count == 1)
                #expect(config.visible.intersection(["Six", "Star", "Mesh", "Aristo"]).count == 1)
            }
        }
    }
}

@Test func ventLimitsAndIndependence() throws {
    var twin = Twin()
    #expect(twin.command("driver.pitch", "-9") == true)
    #expect(twin.command("center.yaw", "15") == true)
    #expect(twin.command("passenger.opening", "44") == true)
    #expect(twin.airflow[.driver].pitch == -9)
    #expect(twin.airflow[.center].yaw == 15)
    #expect(twin.airflow[.passenger].opening == 44)
    #expect(twin.airflow[.center].opening == 0)
    #expect(twin.airflow[.passenger].pitch == 0)
    let before = twin
    for (key, value) in [
        ("driver.pitch", "9.01"), ("driver.yaw", "NaN"), ("center.opening", "-1"),
        ("passenger.opening", "inf"), ("front.pitch", "0"), ("driver..yaw", "0"),
    ] {
        #expect(twin.command(key, value) == false)
        #expect(twin == before)
    }
    let bytes = try JSONEncoder().encode(twin)
    #expect(try JSONDecoder().decode(Twin.self, from: bytes) == before)
}

@Test func cockpitControlsAreVirtualAndTyped() {
    var twin = Twin()
    #expect(twin.command("inside", "on") == true)
    #expect(twin.command("ignition", "off") == true)
    #expect(twin.command("beam", "high") == true)
    #expect(twin.command("signal", "hazard") == true)
    #expect(twin.command("signal", "both") == false)
    #expect(twin.command("ignition", "start") == false)
    #expect(twin.command("usb", "on") == false)
    #expect(twin.inside && !twin.ignition && twin.beam == .high && twin.signal == .hazard)
}
