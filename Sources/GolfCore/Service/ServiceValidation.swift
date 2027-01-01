import Foundation

public enum ServiceError: LocalizedError, Equatable, Sendable {
    case invalid(String)
    case changed

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): message
        case .changed: "Le carnet a changé depuis son ouverture. Rechargez-le avant de réessayer."
        }
    }
}

public enum ServiceInput {
    public static let mileageRange = 0...9_999_999
    public static let daysRange = 1...365
    public static let distanceRange = 1...50_000

    public static func mileage(_ text: String) -> Int? {
        let value = text.filter { !$0.isWhitespace }
        guard value.allSatisfy({ "0123456789".contains($0) }),
            let km = Int(value), mileageRange.contains(km)
        else { return nil }
        return km
    }

    public static func cost(_ text: String) -> Decimal? {
        var value = text.filter { !$0.isWhitespace }.replacingOccurrences(of: ",", with: ".")
        if value.last == "€" { value.removeLast() }
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), (1...9).contains(parts[0].count),
            parts.count == 1 || (1...2).contains(parts[1].count),
            parts.allSatisfy({ $0.allSatisfy { "0123456789".contains($0) } })
        else { return nil }
        return Decimal(string: value, locale: Locale(identifier: "en_US_POSIX"))
    }
}

extension ServiceLog {
    func check() throws {
        let distances = ServiceInput.mileageRange
        func validDate(_ date: Date) -> Bool { (0...7_258_118_400).contains(date.timeIntervalSince1970) }
        guard ServiceInput.daysRange.contains(warningDays), ServiceInput.distanceRange.contains(warningKm),
            Set(readings.map(\.id)).count == readings.count,
            readings.allSatisfy({ distances.contains($0.km) && validDate($0.date) })
        else { throw ServiceError.invalid("Relevé kilométrique ou seuil d’alerte invalide.") }

        var parents = [UUID: UUID]()
        var settled = Set<UUID>()
        let ids = Set(entries.map(\.id))
        guard ids.count == entries.count, Set(attachments.map(\.id)).count == attachments.count else {
            throw ServiceError.invalid("Identifiants en double dans le carnet.")
        }

        for e in entries {
            guard validDate(e.date), !e.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                e.cost.map({ $0 >= 0 && $0 < 1_000_000_000 }) ?? true,
                e.odometer.map(distances.contains) ?? true, e.nextKm.map(distances.contains) ?? true,
                e.nextDate.map(validDate) ?? true, e.removedAt.map(validDate) ?? true
            else { throw ServiceError.invalid("Date, kilométrage, titre ou coût non valide.") }

            if e.isPlan {
                guard e.hasReminder, e.cost == nil, e.odometer == nil, e.renews == nil else {
                    throw ServiceError.invalid("Un rappel seul exige une date ou un kilométrage cible.")
                }
            } else {
                if let km = e.odometer, let target = e.nextKm, target <= km {
                    throw ServiceError.invalid("L’échéance doit dépasser le kilométrage de l’intervention.")
                }
                if let due = e.nextDate, due <= e.date {
                    throw ServiceError.invalid("L’échéance doit suivre la date de l’intervention.")
                }
            }
            if let original = e.renews {
                guard ids.contains(original) else {
                    throw ServiceError.invalid("Échéance d’origine introuvable.")
                }
                if e.removedAt == nil && !settled.insert(original).inserted {
                    throw ServiceError.invalid(
                        "Cette échéance a déjà été soldée par une autre intervention.")
                }
                parents[e.id] = original
            }
            for document in e.attachments { try document.check() }
        }
        // Each edge is traversed at most once, even for long service histories.
        var seen = Set<UUID>()
        for entry in entries {
            var path = Set<UUID>()
            var current = entry.id
            while let parent = parents[current], !seen.contains(current) {
                guard path.insert(current).inserted else {
                    throw ServiceError.invalid("Boucle dans l’historique des échéances.")
                }
                current = parent
            }
            seen.formUnion(path)
        }
    }
}
