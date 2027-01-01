import Foundation

/// An analysis kept to compare with the next one, before and after a repair.
public struct Capture: Codable, Identifiable, Equatable, Sendable {
    public struct Point: Codable, Identifiable, Equatable, Sendable {
        public let id: Int
        public let time: Double
        public let values: [Double?]
        public init(id: Int, time: Double, values: [Double?]) {
            self.id = id
            self.time = time
            self.values = values
        }
    }
    public let id: UUID
    public let date: Date
    public let analysis: String
    public let identity: String
    public let demo: Bool
    public let units: [String]
    public let points: [Point]
    public let marks: [Double]

    public init(date: Date = .now, analysis: String, identity: String, demo: Bool, units: [String], points: [Point], marks: [Double]) {
        id = UUID()
        self.date = date
        self.analysis = analysis
        self.identity = identity
        self.demo = demo
        self.units = units
        self.points = points
        self.marks = marks
    }

    /// A curve needs a few hundred points, the file stays small.
    public static func thin(_ points: [Point], to limit: Int = 600) -> [Point] {
        let step = max(1, Int((Double(points.count) / Double(limit)).rounded(.up)))
        return step == 1 ? points : points.enumerated().filter { $0.offset % step == 0 || $0.offset == points.count - 1 }.map(\.element)
    }
    public static func closest(_ points: [Point], to time: Double) -> Point? { points.min { abs($0.time - time) < abs($1.time - time) } }
    public var peak: [Double?] { units.indices.map { values(of: $0).max() } }
    /// Numbers of one field, without the readings where it was missing.
    public func values(of index: Int) -> [Double] { points.compactMap { $0.values.indices.contains(index) ? $0.values[index] : nil } }
}
