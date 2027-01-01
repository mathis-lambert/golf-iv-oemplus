import Foundation
import GolfCore
import Tuning

/// Everything the app reads back from a backup, checked before it replaces anything.
struct BackupContents: Sendable {
    let garage: GarageData
    let vehicle: Vehicle
    let reports: [Report]
    let units: [UnitBackup]
    let captures: [Capture]
    let repairs: RepairBook

    static let validate: WorkshopArchive.Check = { records, _ in _ = try BackupContents(records) }

    init(_ records: [String: Data]) throws {
        func decoded<T: Decodable>(_ name: String, or fallback: T) throws -> T {
            guard let data = records[name + ".json"] else { return fallback }
            do { return try JSONDecoder().decode(T.self, from: data) } catch {
                throw WorkshopArchive.Failure.invalid(name + ".json")
            }
        }
        garage = try decoded("garage", or: GarageData())
        vehicle = try decoded("profil", or: Vehicle())
        reports = try decoded("rapports", or: [])
        units = try decoded("calculateurs", or: [])
        captures = try decoded("mesures", or: [])
        repairs = try decoded("reparations", or: RepairBook())
        try repairs.check()
        for (name, data) in records where name.hasPrefix(WorkshopArchive.maps + "/") {
            do {
                if name.hasSuffix(MapStore.tableSuffix) { _ = try JSONDecoder().decode(MapTable.self, from: data) } else { _ = try Project(encoded: data) }
            } catch { throw WorkshopArchive.Failure.invalid(name) }
        }
        guard garage.current.isValid, garage.projects.allSatisfy({ $0.build.isValid && !$0.title.isEmpty }),
            Set(garage.projects.map(\.id)).count == garage.projects.count
        else { throw WorkshopArchive.Failure.invalid("garage.json") }
        guard Set(reports.map(\.id)).count == reports.count else { throw WorkshopArchive.Failure.invalid("rapports.json") }
        guard units.allSatisfy({ $0.module != nil }) else { throw WorkshopArchive.Failure.invalid("calculateurs.json") }
    }
}
