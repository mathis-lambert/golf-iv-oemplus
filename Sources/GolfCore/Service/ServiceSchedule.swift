import Foundation

/// Optional starting points only. See docs/entretien.md for model year, PR and market conditions.
public enum ServiceSchedule: String, CaseIterable, Sendable, Codable {
    case oil, inspection, cabinFilter, airFilter, dieselFilter, timingBelt, brakeFluid, frenchInspection

    public var title: String {
        switch self {
        case .oil: "Vidange et filtre à huile"
        case .inspection: "Révision périodique"
        case .cabinFilter: "Filtre d’habitacle"
        case .airFilter: "Filtre à air moteur"
        case .dieselFilter: "Filtre à gazole"
        case .timingBelt: "Courroie et galet tendeur"
        case .brakeFluid: "Liquide de frein"
        case .frenchInspection: "Contrôle technique"
        }
    }

    public var category: ServiceKind {
        switch self {
        case .brakeFluid: .brakes
        case .cabinFilter, .inspection: .other
        case .frenchInspection: .inspection
        default: .engine
        }
    }

    public var kilometers: Int? {
        switch self {
        case .oil: 15_000
        case .inspection, .cabinFilter: 30_000
        case .airFilter, .dieselFilter: 60_000
        case .timingBelt: 90_000
        case .brakeFluid, .frenchInspection: nil
        }
    }

    public var months: Int? {
        switch self {
        case .oil: 12
        case .inspection, .cabinFilter, .brakeFluid, .frenchInspection: 24
        case .airFilter: 48
        case .dieselFilter, .timingBelt: nil
        }
    }

    public func suggestedDue(after date: Date, km: Int?, calendar: Calendar = .current)
        -> (date: Date?, km: Int?)
    {
        let nextDate = months.flatMap { calendar.date(byAdding: .month, value: $0, to: date) }
        guard let km, let kilometers, (0...9_999_999 - kilometers).contains(km) else {
            return (nextDate, nil)
        }
        return (nextDate, km + kilometers)
    }
}
