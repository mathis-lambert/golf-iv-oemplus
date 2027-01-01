import Foundation
import GolfCore

/// What the owner says about the car. The body, year and equipment live in the 3D configuration.
struct Vehicle: Codable, Equatable {
    enum Gearbox: String, Codable, CaseIterable {
        case five = "5 vitesses", six = "6 vitesses", automatic = "Automatique"
    }
    var name = "Ma Golf"
    var engine = ""
    var gearbox = Gearbox.five
    /// Control units the owner compared with the car, address to identity. Writing starts there.
    var verified = [String: String]()
    /// Manual chosen by the owner when several fit, address to family.
    var labels: [String: String]?
    /// Outputs already seen during a test, address to list.
    var outputs: [String: KnownOutputs]?

    var motor: Engine? { Engine.range.first { $0.code == engine } }
    var family: EngineFamily { motor?.family ?? .dieselUnit }
    var summary: String { motor.map { "\($0.title) \($0.power) ch" } ?? "Moteur à préciser" }
}

struct GarageData: Codable {
    var current = Configuration()
    var projects: [BuildProfile] = []
}

enum Mode: String, CaseIterable, Codable {
    case simulation = "Simulation"
    case usb = "USB direct"
}

struct Report: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    let mode: Mode
    var readings: [Reading] = []
    var failures: [String: String] = [:]
    /// Generic check of the engine, when the report comes from one.
    var check: OBDReport?
    /// Read again right after an erasure.
    var erased: Bool?
    /// Copy made just before an erasure: its faults are about to go.
    var leaving: Bool?
    var faults: [(module: Module, fault: Fault)] {
        readings.flatMap { reading in
            guard let module = reading.module else { return [(module: Module, fault: Fault)]() }
            return (reading.codes ?? []).map { (module, $0) }
        }
    }
    var memories: [FaultMemory] {
        readings.compactMap { reading in
            guard let module = reading.module, let codes = reading.codes else { return nil }
            return FaultMemory(report: id, date: date, module: module, faults: codes, generic: check != nil, erased: erased ?? false)
        }
    }
    /// Control units that answered without giving their fault memory.
    var unread: Int { readings.filter { $0.codes == nil }.count }
    var summary: String {
        let count = faults.count
        let missing = unread + failures.count
        return plural(readings.count, "calculateur") + ", " + (count == 0 ? "aucun défaut lu" : plural(count, "défaut")) + (missing > 0 ? ", \(missing) sans réponse complète" : "")
    }
}

/// Volkswagen part number written in an identity, without its spaces.
func partNumber(in text: String) -> String? {
    text.uppercased().firstMatch(of: /(?:^|[^0-9A-Z])([0-9][0-9A-Z]{2} ?[0-9]{3} ?[0-9]{3}(?: ?[A-Z]{1,2})?)(?![0-9A-Z])/).map { $0.1.filter { $0 != " " } }
}

struct Event: Identifiable {
    let id = UUID()
    let date = Date()
    let text: String
}
