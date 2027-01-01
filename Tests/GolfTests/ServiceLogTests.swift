import Foundation
import GolfCore
import Testing

struct ServiceLogTests {
    private let friday = Date(timeIntervalSince1970: 1_767_312_000)
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    @Test func intervalsAreExplicitAndDoNotInventMileage() throws {
        #expect(ServiceSchedule.allCases.count == 8)
        let oil = ServiceSchedule.oil.suggestedDue(after: friday, km: 125_319, calendar: calendar)
        #expect(oil.km == 140_319)
        #expect(oil.date == calendar.date(byAdding: .year, value: 1, to: friday))
        #expect(ServiceSchedule.oil.suggestedDue(after: friday, km: nil).km == nil)
        #expect(ServiceSchedule.timingBelt.suggestedDue(after: friday, km: 0).date == nil)
        #expect(ServiceSchedule.timingBelt.suggestedDue(after: friday, km: 8).km == 90_008)
        #expect(ServiceSchedule.brakeFluid.kilometers == nil)
        #expect(ServiceSchedule.frenchInspection.months == 24)
        #expect(ServiceSchedule.airFilter.months == 48)
        #expect(ServiceSchedule.dieselFilter.kilometers == 60_000)
        #expect(ServiceSchedule.inspection.months == ServiceSchedule.cabinFilter.months)
    }

    @Test func frenchAmountsAreExactAndFailClosed() throws {
        #expect(ServiceInput.mileage("1 024 854") == 1_024_854)
        #expect(ServiceInput.mileage("0") == 0)
        #expect(ServiceInput.cost("123 455,30 €") == Decimal(12_345_530) / 100)
        #expect(ServiceInput.cost("0.25") == Decimal(1) / 4)
        for text in ["", "-3", "12,34,56", "3e2", "3m", "1.2!", "10€5", "0,12€€", "1.005", "99999999999"] {
            #expect(ServiceInput.cost(text) == nil)
            #expect(ServiceInput.mileage(text) == nil)
        }
    }

    @Test func triggersOnFirstReachedBoundaryAndOrdersByUrgency() throws {
        var log = ServiceLog()
        for days in [30, 0, 31, -1] {
            var e = Intervention(title: String(days), operation: .reminder)
            e.nextDate = calendar.date(byAdding: .day, value: days, to: friday)
            log.record(e)
        }
        let reminders = log.reminders(asOf: friday.addingTimeInterval(1_200), calendar: calendar)
        #expect(reminders.map(\.state) == [.overdue, .overdue, .soon, .planned])
        #expect(reminders.compactMap(\.daysLeft) == [-1, 0, 30, 31])
        log.warningDays = 1
        #expect(
            log.reminders(asOf: friday, calendar: calendar).map(\.state) == [
                .overdue, .overdue, .planned, .planned,
            ])
    }

    @Test func missingMeterDoesNotHideKnownDateAlert() throws {
        var log = ServiceLog()
        var e = Intervention(title: "Vidange", operation: .reminder)
        e.nextKm = 30_000
        e.nextDate = calendar.date(byAdding: .month, value: 2, to: friday)
        log.record(e)
        #expect(log.history.isEmpty)
        #expect(log.latest == nil)
        #expect(log.reminders(asOf: friday).first?.state == .unknown)
        #expect(log.reminders(asOf: try #require(e.nextDate)).first?.state == .overdue)
        log.readings = [MeterReading(date: friday, km: 28_999)]
        #expect(log.reminders(asOf: friday).first?.state == .planned)
        log.readings[0].km = 29_000
        #expect(log.reminders(asOf: friday).first?.state == .soon)
        log.warningKm = 500
        #expect(log.reminders(asOf: friday).first?.state == .planned)
        log.readings[0].km = 30_000
        #expect(log.reminders(asOf: friday).first?.state == .overdue)
    }

    @Test func completionIsTraceableAndReversible() throws {
        var log = ServiceLog()
        var initial = Intervention(
            title: "Plaquettes", kind: .brakes, operation: .repair, reports: [UUID()])
        initial.notes = "Arrière"
        initial.odometer = 130_000
        initial.nextKm = 140_000
        initial.cost = 95
        log.record(initial)
        var next = initial.completion(on: initial.date.addingTimeInterval(10))
        #expect(next.operation == .repair)
        #expect(next.renews == initial.id)
        #expect(next.id != initial.id)
        #expect(next.reports.isEmpty && next.attachments.isEmpty && next.notes.isEmpty)
        #expect(next.cost == nil && next.odometer == nil && !next.hasReminder)
        next.odometer = 139_000
        next.nextKm = 160_000
        log.record(next)
        #expect(log.history.count == 2)
        #expect(log.reminders.map(\.id) == [next.id])
        #expect(log.latest?.km == 139_000)
        next.removedAt = .now
        log.record(next)
        #expect(log.latest?.km == 130_000)
        #expect(log.reminders.map(\.id) == [initial.id])
    }
}
