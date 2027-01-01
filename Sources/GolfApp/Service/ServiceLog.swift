import GolfCore
import SwiftUI

extension DueState {
    var color: Color {
        switch self {
        case .overdue: Theme.red
        case .soon: Theme.amber
        case .unknown: Theme.steel
        case .planned: Theme.green
        }
    }
}

extension ServiceReminder {
    var summary: String {
        let distance =
            kilometersLeft.map { km in
                if km < 0 { return "Dépassé de \((-km).km)" }
                if km == 0 { return "Kilométrage atteint" }
                return "Dans \(km.km)"
            } ?? entry.nextKm.map { "À \($0.km)" }
        let date = daysLeft == 0 ? "Aujourd’hui" : entry.nextDate?.day
        return [distance, date].compactMap { $0 }.joined(separator: " · ")
    }
}
extension Intervention {
}

extension ServiceKind {
    var icon: String {
        switch self {
        case .engine: "engine.combustion"
        case .brakes: "exclamationmark.brakesignal"
        case .tyres: "tirepressure"
        case .electric: "bolt"
        case .inspection: "checklist"
        case .body: "car.side"
        case .other: "wrench.and.screwdriver"
        }
    }
}

extension ServiceSchedule {
    var icon: String {
        switch self {
        case .oil: "oilcan"
        case .inspection: "checklist"
        case .cabinFilter: "air.purifier"
        case .airFilter: "wind"
        case .dieselFilter: "fuelpump"
        case .timingBelt: "gearshape.2"
        case .brakeFluid: "drop"
        case .frenchInspection: "car.badge.gearshape"
        }
    }
}
