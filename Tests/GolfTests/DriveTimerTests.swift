import Foundation
import GolfCore
import Testing

private func timer(_ from: Double, _ to: Double, _ points: [(Int, Double)]) -> DriveTimer {
    var timer = DriveTimer(from: from, to: to)
    for (second, speed) in points { timer.add(second: second, speed: speed) }
    return timer
}

@Test func standingStartIsInterpolated() throws {
    let run = timer(0, 100, [(0, 0), (1, 0), (2, 20), (3, 45), (4, 70), (5, 90), (6, 110)])
    let result = try #require(run.results.first)
    #expect(run.results.count == 1 && result.start == 1 && result.end == 5.5 && result.seconds == 4.5 && result.margin == 1)
    #expect(run.state == .done(result))
}

@Test func rollingStartIsInterpolatedAtBothEnds() throws {
    let run = timer(80, 120, [(0, 70), (1, 90), (2, 105), (3, 115), (5, 125)])
    let result = try #require(run.best)
    #expect(result.start == 0.5 && result.end == 4 && result.margin == 2)
    // Both speeds crossed between two readings.
    let short = try #require(timer(80, 120, [(0, 60), (1, 140)]).best)
    #expect(short.start == 0.25 && short.end == 0.75)
}

@Test func timerNeedsItsStartingSpeed() {
    #expect(timer(0, 100, [(0, 30), (1, 80), (2, 120)]).results.isEmpty)
    #expect(timer(80, 120, [(0, 90), (1, 130)]).results.isEmpty)
    #expect(timer(0, 100, [(0, 0)]).state == .ready)
    #expect(timer(0, 100, [(0, 12)]).state == .waiting)
    #expect(timer(80, 120, [(0, 50)]).state == .ready)
    #expect(timer(0, 100, [(0, 0), (1, 10), (2, 25)]).state == .running(2))
}

@Test func timerGivesUpHonestly() {
    // Silence, lifted foot, stop, endless crawl.
    #expect(timer(0, 100, [(0, 0), (1, 30), (5, 90), (6, 110)]).results.isEmpty)
    #expect(timer(0, 100, [(0, 0), (1, 60), (2, 45), (3, 80), (4, 110)]).results.isEmpty)
    #expect(timer(0, 100, [(0, 0), (1, 40), (2, 0)]).state == .ready)
    #expect(timer(80, 120, [(0, 70), (1, 85), (2, 78)]).state == .ready)
    #expect(timer(0, 100, [(0, 0)] + (1...70).map { ($0, Double($0)) } + [(71, 110)]).results.isEmpty)
    // A gear change costs a little speed, readings out of order are ignored.
    #expect(timer(0, 100, [(0, 0), (1, 40), (2, 37), (2, 0), (3, 70), (4, 100)]).best?.seconds == 4)
}

@Test func timerKeepsTheBestAttempt() {
    let run = timer(0, 100, [(0, 0), (1, 50), (2, 100), (3, 40), (4, 0), (5, 100), (6, 0)])
    #expect(run.results.map(\.seconds) == [2, 1] && run.best?.seconds == 1 && run.state == .ready)
}

@Test func timerSkipsReadingsWithoutSpeed() {
    var run = DriveTimer(from: 0, to: 100)
    run.add(DriveSample(second: 0, values: [.speed: 0]))
    run.add(DriveSample(second: 1, values: [.rpm: 3_000]))
    run.add(DriveSample(second: 2, values: [.speed: 100]))
    #expect(run.best?.seconds == 2 && run.best?.margin == 2)
}

@Test func demonstrationTripIsAliveAndTimed() throws {
    var sprint = DriveTimer(from: 0, to: 100), overtake = DriveTimer(from: 80, to: 120)
    let trip = (0...219).map { DriveSample(second: $0, simulated: Sample.make(.road, time: Double($0))) }
    for point in trip { sprint.add(point); overtake.add(point) }
    #expect(trip.allSatisfy { $0.valid })
    #expect(sprint.results.count == 2 && overtake.results.count == 2)
    let standing = try #require(sprint.best), rolling = try #require(overtake.best)
    #expect((10...13).contains(standing.seconds) && (6...10).contains(rolling.seconds))
    #expect(trip[0][.speed] == 0 && trip.contains { $0[.pressure]! > 200 } && trip.allSatisfy { $0[.rpm]! < 4_300 })
    // The needles never jump: a loop ends where it starts.
    #expect(zip(trip, trip.dropFirst()).allSatisfy { abs($0[.speed]! - $1[.speed]!) < 20 })
}
