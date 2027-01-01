import Foundation

public struct DriveHeader: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let start: Date
    public let simulation: String?
    public var source: String { simulation.map { "Simulation · " + $0 } ?? "USB · ISO 9141-2" }

    public init(simulation: String?, id: UUID = UUID(), start: Date = Date()) {
        self.id = id
        self.start = start
        self.simulation = simulation
    }
}

public enum DriveEvent: Codable, Equatable, Sendable {
    case start(DriveHeader)
    case sample(DriveSample)
    case marker(Int, String)
    case end
}

public struct DriveRun: Sendable {
    public let header: DriveHeader
    public private(set) var samples: [DriveSample] = []
    public private(set) var marks: [Int: String] = [:]
    public private(set) var complete = false

    public init(header: DriveHeader) { self.header = header }

    public mutating func append(_ event: DriveEvent) throws {
        guard !complete else { throw DriveError.invalid }
        switch event {
        case .start: throw DriveError.invalid
        case .sample(let sample):
            guard sample.valid, sample.second > (samples.last?.second ?? -1),
                header.simulation != nil || sample[.volts] == nil else { throw DriveError.invalid }
            samples.append(sample)
        case .marker(let second, let label):
            guard samples.last?.second == second, label.count <= 100, !label.isEmpty,
                marks[second] == nil else { throw DriveError.invalid }
            marks[second] = label
        case .end: complete = true
        }
    }

    public var csv: String {
        let locale = Locale(identifier: "en_US_POSIX")
        let signals = DriveSignal.allCases
        let first = "source,utc,second,rpm,km_h,coolant_c,absolute_kpa,intake_c,flow_g_s,load_pct,throttle_pct,volts,marker"
        let rows = samples.map { sample in
            let stamp = header.start.addingTimeInterval(Double(sample.second)).ISO8601Format()
            let values = signals.map { signal in
                sample[signal].map { String(format: "%.2f", locale: locale, $0) } ?? ""
            }
            let mark = marks[sample.second].map { "\"Repère · " + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" } ?? ""
            let fields = [header.source, stamp, String(sample.second)] + values + [mark]
            return fields.joined(separator: ",")
        }
        return ([first] + rows).joined(separator: "\n")
    }

    /// Keep both extrema per bucket in chronological order, also for very long recordings.
    public func envelope(_ signal: DriveSignal, pixels: Int) -> [DriveSample] {
        let stride = max(1, samples.count / max(1, pixels))
        guard stride > 2 else { return samples }
        var result = [DriveSample]()
        for base in Swift.stride(from: 0, to: samples.count, by: stride) {
            let group = samples[base..<min(base + stride, samples.count)].filter { $0[signal] != nil }
            guard let low = group.min(by: { $0[signal]! < $1[signal]! }),
                  let high = group.max(by: { $0[signal]! < $1[signal]! }) else { continue }
            result.append(low.second <= high.second ? low : high)
            if low.second != high.second { result.append(low.second < high.second ? high : low) }
        }
        if let first = samples.first(where: { $0[signal] != nil }), result.first?.second != first.second {
            result.insert(first, at: 0)
        }
        if let last = samples.last(where: { $0[signal] != nil }), result.last?.second != last.second {
            result.append(last)
        }
        return result
    }
}

public enum DriveError: String, LocalizedError {
    case invalid = "Relevé de roulage incomplet ou invalide."
    case exists = "Ce trajet est déjà enregistré sur ce Mac."
    case write = "Impossible de poursuivre l’écriture du relevé."
    case empty = "Aucun échantillon exploitable."
    public var errorDescription: String? { rawValue }
}

/// Append-only JSON lines. A crash can discard only the last unterminated line.
public struct DriveArchive: Sendable {
    private let directory: URL
    public init(directory: URL) { self.directory = directory }
    public func url(_ id: UUID) -> URL { directory.appending(path: id.uuidString + ".jsonl") }

    public func index() throws -> (headers: [DriveHeader], skipped: Int) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: directory.path) { return ([], 0) }
        let files = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "jsonl" }
        var result: [DriveHeader] = []
        for file in files {
            do {
                try Self.checkFile(file)
                let handle = try FileHandle(forReadingFrom: file)
                defer { try? handle.close() }
                guard let data = try handle.read(upToCount: 4096), let lf = data.firstIndex(of: 10) else { continue }
                result.append(try Self.decodeHeader(data[..<lf], file: file))
            } catch { continue }
        }
        return (result.sorted { $0.start > $1.start }, files.count - result.count)
    }

    private static func checkFile(_ file: URL) throws {
        let info = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard info.isSymbolicLink != true, info.isRegularFile == true, let size = info.fileSize,
              size > 0, size < 48_000_000 else { throw DriveError.invalid }
    }

    private static func decodeHeader(_ line: Data, file: URL?) throws -> DriveHeader {
        guard line.count < 4096, case let .start(header) = try JSONDecoder().decode(DriveEvent.self, from: line),
            header.simulation.map({ (1...80).contains($0.utf8.count) }) ?? true,
            header.start.timeIntervalSince1970 > 0, header.start.timeIntervalSince1970 < 4102444800
        else { throw DriveError.invalid }
        if let file, file.lastPathComponent != header.id.uuidString + ".jsonl" { throw DriveError.invalid }
        return header
    }

    public static func read(file: URL, checkName: Bool = true) throws -> DriveRun {
        try checkFile(file)
        let bytes = try Data(contentsOf: file, options: .mappedIfSafe)
        guard let last = bytes.lastIndex(of: 10) else { throw DriveError.invalid }
        guard let first = bytes.firstIndex(of: 10), bytes.count - last <= 4096 else {
            throw DriveError.invalid
        }
        var run = try DriveRun(header: decodeHeader(bytes[..<first], file: checkName ? file : nil))
        let decoder = JSONDecoder()
        var start = first + 1
        while start <= last {
            guard let end = bytes[start...].firstIndex(of: 10), end > start, end - start < 4096 else {
                throw DriveError.invalid
            }
            try run.append(decoder.decode(DriveEvent.self, from: bytes[start..<end]))
            start = end + 1
        }
        if start < bytes.count && (run.complete || bytes[start] != 123) { throw DriveError.invalid }
        return run
    }

    public static func validate(file: URL) throws { _ = try read(file: file) }

    public func saveImported(_ file: URL) throws -> DriveRun {
        let run = try Self.read(file: file, checkName: false)
        guard !run.samples.isEmpty else { throw DriveError.empty }
        let target = url(run.header.id)
        guard !FileManager.default.fileExists(atPath: target.path) else { throw DriveError.exists }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var data = try Self.line(.start(run.header))
        for sample in run.samples {
            data.append(try Self.line(.sample(sample)))
            if let label = run.marks[sample.second] { data.append(try Self.line(.marker(sample.second, label))) }
        }
        if run.complete { data.append(try Self.line(.end)) }
        let temporary = directory.appending(path: UUID().uuidString + ".partial")
        try data.write(to: temporary, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try FileManager.default.moveItem(at: temporary, to: target)
        return run
    }

    public static func line(_ value: DriveEvent) throws -> Data {
        var line = try JSONEncoder().encode(value)
        guard line.count < 4096 else { throw DriveError.invalid }
        line.append(10)
        return line
    }

    public func begin(_ header: DriveHeader) throws -> FileHandle {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = url(header.id)
        try Self.line(.start(header)).write(to: file, options: .withoutOverwriting)
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        return handle
    }
}
