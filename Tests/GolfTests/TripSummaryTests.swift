import GolfCore
import Testing

@Test func tripSummaryAddsUpTheReadings() throws {
    let points: [(Int, Double, Double, Double)] = [(0, 0, 60, 100), (1, 36, 65, 150), (2, 36, 72, 201.3), (3, 72, 68, 120)]
    let trip = TripSummary(points.map { DriveSample(second: $0, values: [.speed: $1, .coolant: $2, .pressure: $3]) })
    let mean = try #require(trip.mean), boost = try #require(trip.boost)
    #expect(abs(trip.kilometres - 0.030) < 1e-9 && trip.measured == 3 && abs(mean - 36) < 1e-9)
    #expect(trip.topSpeed == 72 && abs(boost - 1) < 1e-9 && trip.warmup == 2)
    #expect(trip.extremes[.coolant] == 60...72 && trip.extremes[.flow] == nil)
}

@Test func tripSummaryLeavesOutWhatItCannotKnow() {
    let trip = TripSummary([(0, 100.0), (1, 100), (20, 100)].map { DriveSample(second: $0, values: [.speed: $1, .coolant: 88]) })
    #expect(trip.measured == 1 && trip.warmup == nil && trip.boost == nil)
    #expect(TripSummary().mean == nil && TripSummary().topSpeed == nil)
    // Still cold at the end.
    #expect(TripSummary([DriveSample(second: 0, values: [.coolant: 20])]).warmup == nil)
}

@Test func demonstrationTripKeepsItsBestTimes() {
    let trip = TripSummary((0...80).map { DriveSample(second: $0, simulated: Sample.make(.road, time: Double($0))) })
    #expect(trip.sprint.best != nil && trip.overtake.best != nil && trip.warmup == 9 && trip.kilometres > 1.5)
}
