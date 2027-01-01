import Foundation

// Raw category strings are also the values in the original entretien.json.
public enum ServiceKind: String, CaseIterable, Codable, Sendable {
    case engine = "Moteur"
    case brakes = "Freinage"
    case tyres = "Pneus et trains"
    case electric = "Électricité"
    case inspection = "Contrôle technique"
    case body = "Carrosserie"
    case other = "Autre"
}

public enum ServiceOperation: String, Codable, Sendable {
    case service, repair, reminder
}

public struct Intervention: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var date: Date
    public var title: String
    public var kind: ServiceKind
    public var odometer: Int?
    public var cost: Decimal?
    public var workshop = ""
    public var notes = ""
    public var nextDate: Date?
    public var nextKm: Int?
    public var reports: Set<UUID>
    public var renews: UUID?
    public var removedAt: Date?
    public var schedule: ServiceSchedule?

    // Missing fields in older logs mean a completed service, without invoices.
    private var type: ServiceOperation?
    private var documents: [ServiceAttachment]?
    public var operation: ServiceOperation {
        get { type ?? .service }
        set { type = newValue }
    }
    public var attachments: [ServiceAttachment] {
        get { documents ?? [] }
        set { documents = newValue }
    }
    public var isPlan: Bool { operation == .reminder }
    public var hasReminder: Bool { nextDate != nil || nextKm != nil }

    public init(
        title: String = "", kind: ServiceKind = .engine, date: Date = .now,
        operation: ServiceOperation = .service, reports: Set<UUID> = [], renews: UUID? = nil,
        schedule: ServiceSchedule? = nil
    ) {
        self.id = UUID()
        self.title = title
        self.kind = kind
        self.date = date
        self.type = operation
        self.reports = reports
        self.renews = renews
        self.schedule = schedule
    }

    /// The new record starts without evidence, costs or guessed mileage.
    public func completion(on date: Date = .now) -> Intervention {
        Intervention(
            title: title, kind: kind, date: date, operation: operation == .repair ? .repair : .service,
            renews: id, schedule: schedule)
    }
}

public struct MeterReading: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    public var km: Int

    public init(id: UUID = UUID(), date: Date = .now, km: Int) {
        self.id = id
        self.date = date
        self.km = km
    }
}

public struct ServiceLog: Codable, Equatable, Sendable {
    public var entries: [Intervention] = []
    public var readings: [MeterReading] = []
    public var warningKm = 1_000
    public var warningDays = 30

    public init() {}

    public var history: [Intervention] { entries.filter { !$0.isPlan && $0.removedAt == nil } }
    public var attachments: [ServiceAttachment] { entries.flatMap(\.attachments) }

    /// Both manual readings and service receipts are observations, never projections.
    public var latest: (km: Int, date: Date)? {
        let records = history.compactMap { e in e.odometer.map { (km: $0, date: e.date) } }
        let manual = readings.map { (km: $0.km, date: $0.date) }
        return (records + manual).max { ($0.date, $0.km) < ($1.date, $1.km) }
    }

    public mutating func record(_ entry: Intervention) {
        if let index = entries.firstIndex(where: { $0.id == entry.id }) {
            entries[index] = entry
        } else {
            entries.append(entry)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case version, entries, readings, warningKm, warningDays
    }

    public init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        entries = try box.decode([Intervention].self, forKey: .entries)
        guard try box.decode(Int.self, forKey: .version) == 1 else { throw ServiceError.invalid("Version du carnet non prise en charge.") }
        readings = try box.decode([MeterReading].self, forKey: .readings)
        warningDays = try box.decode(Int.self, forKey: .warningDays)
        warningKm = try box.decode(Int.self, forKey: .warningKm)
    }

    public func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: CodingKeys.self)
        try box.encode(1, forKey: .version)
        try box.encode(entries, forKey: .entries)
        try box.encode(readings, forKey: .readings)
        try box.encode(warningDays, forKey: .warningDays)
        try box.encode(warningKm, forKey: .warningKm)
    }
}

extension ServiceLog {
    /// Entering an older receipt is valid. Only flag contradictions in chronological order.
    public func inconsistent(km: Int, on date: Date, ignoring id: UUID? = nil) -> Bool {
        let recorded = history.compactMap { e in
            e.odometer.map { MeterReading(id: e.id, date: e.date, km: $0) }
        }
        return (recorded + readings).contains {
            $0.id != id && (($0.date <= date && $0.km > km) || ($0.date > date && $0.km < km))
        }
    }
}
