import Foundation
import GolfCore

/// One car of the owner. Its reports, copies, drives, book and maps live in its own folder.
struct CarCard: Codable, Identifiable, Equatable {
    var id = UUID()
    /// Nil for the car the app was born with, kept where it has always been.
    var folder: String?
    var name: String
    var summary: String
    var rgb: Int
}

/// Cars of the owner, in the order they were added.
struct Fleet: Codable, Equatable {
    var cars: [CarCard]
    var active: UUID
    var current: CarCard { cars.first { $0.id == active } ?? cars[0] }
    /// A list that cannot be trusted never hides the first car.
    var sound: Fleet {
        guard !cars.isEmpty, Set(cars.map(\.id)).count == cars.count else { return .first }
        return Fleet(cars: cars, active: cars.contains { $0.id == active } ? active : cars[0].id)
    }
    static var first: Fleet {
        let car = CarCard(name: "Ma Golf", summary: "", rgb: 0x2B3AD6)
        return Fleet(cars: [car], active: car.id)
    }
}

/// Connectors the owner has chosen before.
struct LinkBook: Codable, Equatable {
    var known = [Connector]()
    var last: Connector?
}
