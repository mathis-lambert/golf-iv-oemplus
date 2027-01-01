import Foundation

/// Times an acceleration between two speeds from readings about one second apart.
public struct DriveTimer: Sendable {
    public struct Result: Equatable, Sendable {
        /// Moments inside the trip, in seconds.
        public let start, end: Double
        /// Widest gap between the readings around the start and the finish.
        public let margin: Double
        public var seconds: Double { end - start }
    }
    public enum State: Equatable, Sendable {
        /// Not in a position to start.
        case waiting
        case ready
        /// Seconds since the start, at the last reading.
        case running(Double)
        case done(Result)
    }

    public let from, to: Double
    public private(set) var state = State.waiting
    public private(set) var results = [Result]()
    public var best: Result? { results.min { $0.seconds < $1.seconds } }

    /// Beyond this silence a straight line between two readings means nothing.
    static let silence = 3
    /// A gear change loses less than this, a lifted foot loses more.
    static let lift = 10.0
    static let limit = 60.0

    private var previous: (second: Int, speed: Double)?
    private var start: (moment: Double, gap: Double)?
    private var peak = 0.0

    public init(from: Double, to: Double) {
        precondition(from >= 0 && to > from)
        self.from = from
        self.to = to
    }

    public mutating func add(_ sample: DriveSample) {
        if let speed = sample[.speed] { add(second: sample.second, speed: speed) }
    }

    public mutating func add(second: Int, speed: Double) {
        if let previous, second <= previous.second { return }
        let before = previous
        previous = (second, speed)
        guard let before, second - before.second <= Self.silence else {
            reset(speed)
            return
        }
        let gap = Double(second - before.second)
        func crossing(_ target: Double) -> Double {
            Double(before.second) + gap * (target - before.speed) / (speed - before.speed)
        }
        if from == 0 ? speed <= 0 : speed < from {
            reset(speed)
            return
        }
        // Leaving a standstill counts from the last reading at zero.
        if from == 0 ? before.speed <= 0 : before.speed < from {
            start = (from == 0 ? Double(before.second) : crossing(from), gap)
            peak = speed
        }
        guard let start else { return }
        peak = max(peak, speed)
        if speed >= to {
            let result = Result(start: start.moment, end: crossing(to), margin: max(start.gap, gap))
            results.append(result)
            state = .done(result)
            self.start = nil
        } else if speed < peak - Self.lift || Double(second) - start.moment > Self.limit {
            self.start = nil
            state = .waiting
        } else {
            state = .running(Double(second) - start.moment)
        }
    }

    private mutating func reset(_ speed: Double) {
        start = nil
        state = (from == 0 ? speed <= 0 : speed < from) ? .ready : .waiting
    }
}
