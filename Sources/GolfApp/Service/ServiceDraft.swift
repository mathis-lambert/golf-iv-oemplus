import Foundation
import GolfCore

struct ServiceDraft: Equatable {
    var item: Intervention
    var km: String
    var cost: String
    var nextKm: String
    var hasDate: Bool
    var nextDate: Date
    var imports: [URL] = []

    init(entry: Intervention) {
        item = entry
        km = entry.odometer.map(String.init) ?? ""
        cost = entry.cost.map { "\($0)".replacingOccurrences(of: ".", with: ",") } ?? ""
        nextKm = entry.nextKm.map(String.init) ?? ""
        hasDate = entry.nextDate != nil
        nextDate =
            entry.nextDate ?? Calendar.current.date(byAdding: .year, value: 1, to: entry.date) ?? entry.date
    }

    var entry: Intervention {
        var result = item
        result.title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        result.workshop = item.workshop.trimmingCharacters(in: .whitespacesAndNewlines)
        result.odometer = ServiceInput.mileage(km)
        result.cost = ServiceInput.cost(cost)
        result.nextDate = hasDate ? nextDate : nil
        result.nextKm = ServiceInput.mileage(nextKm)
        return result
    }

    var issue: String? {
        let e = entry
        if e.title.isEmpty { return "Précise l’intitulé de la fiche." }
        if !km.isEmpty && e.odometer == nil { return "Entre un kilométrage entier." }
        if !cost.isEmpty && e.cost == nil { return "Montant invalide. Exemple 49,90 €." }
        if !nextKm.isEmpty && e.nextKm == nil { return "L’échéance en kilomètres doit être entière." }
        if e.isPlan && !e.hasReminder { return "Ajoute une échéance en date ou en kilomètres." }
        if let km = e.odometer, let next = e.nextKm, next <= km {
            return "L’échéance doit dépasser le kilométrage relevé."
        }
        if let due = e.nextDate, !e.isPlan,
            Calendar.current.compare(due, to: e.date, toGranularity: .day) != .orderedDescending
        {
            return "L’échéance doit suivre le jour de l’intervention."
        }
        return nil
    }
}
