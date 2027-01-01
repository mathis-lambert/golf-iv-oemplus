import Foundation

public enum DueState: Int, Sendable {
    case overdue, soon, unknown, planned

    public var label: String {
        switch self {
        case .overdue: "Échue"
        case .soon: "À prévoir"
        case .unknown: "Compteur requis"
        case .planned: "Planifiée"
        }
    }
}

public struct ServiceReminder: Identifiable, Sendable {
    public let entry: Intervention
    public let state: DueState
    public let daysLeft: Int?
    public let kilometersLeft: Int?
    public var id: UUID { entry.id }
    public var title: String { entry.title }
    fileprivate let priority: Double

    fileprivate init(
        _ entry: Intervention, today: Date, calendar: Calendar, km: Int?, warningKm: Int, warningDays: Int
    ) {
        self.entry = entry
        daysLeft = entry.nextDate.flatMap {
            calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: $0)).day
        }
        kilometersLeft = entry.nextKm.flatMap { next in km.map { next - $0 } }

        // Compare proximity in alert windows without converting km to imaginary travel days.
        priority = min(
            daysLeft.map { Double($0) / Double(max(1, warningDays)) } ?? .infinity,
            kilometersLeft.map { Double($0) / Double(max(1, warningKm)) } ?? .infinity)
        if priority <= 0 {
            state = .overdue
        } else if priority <= 1 {
            state = .soon
        } else if entry.nextKm != nil && km == nil {
            state = .unknown
        } else {
            state = .planned
        }
    }
}

extension ServiceLog {
    public var reminders: [ServiceReminder] { reminders(asOf: .now) }
    public var alerts: [ServiceReminder] { reminders.filter { $0.state == .overdue || $0.state == .soon } }

    public func reminders(asOf date: Date, calendar: Calendar = .current) -> [ServiceReminder] {
        let active = entries.filter { $0.removedAt == nil }
        let settled = Set(active.compactMap(\.renews))
        let day = calendar.startOfDay(for: date)
        let current = latest?.km
        return active.compactMap { (e) -> ServiceReminder? in
            guard e.hasReminder, !settled.contains(e.id) else { return nil }
            return ServiceReminder(
                e, today: day, calendar: calendar, km: current, warningKm: warningKm,
                warningDays: warningDays)
        }.sorted {
            if $0.state != $1.state { return $0.state.rawValue < $1.state.rawValue }
            if $0.priority != $1.priority { return $0.priority < $1.priority }
            return $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
    }
}
