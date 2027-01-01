import Foundation

/// A single consumer keeps sample and marker writes in order. A failed
/// write aborts the stream before another line can be appended to it.
public struct DriveJournal: Sendable {
    private let input: AsyncStream<DriveEvent>.Continuation
    private let output: Task<Void, Error>

    public init(archive: DriveArchive, header: DriveHeader) {
        let (events, continuation) = AsyncStream<DriveEvent>.makeStream(bufferingPolicy: .bufferingOldest(64))
        input = continuation
        output = Task.detached(priority: .utility) {
            defer { continuation.finish() }
            let file = try archive.begin(header)
            try await Self.write(events, to: file)
        }
    }

    private static func write(_ events: AsyncStream<DriveEvent>, to file: FileHandle) async throws {
        var syncedAt = -10
        do {
            for await event in events {
                try file.write(contentsOf: DriveArchive.line(event))
                if case .sample(let point) = event, point.second - syncedAt >= 10 {
                    try file.synchronize()
                    syncedAt = point.second
                }
            }
            try file.synchronize()
        } catch {
            try? file.close()
            throw error
        }
        try file.close()
    }

    public func send(_ event: DriveEvent) throws {
        guard case .enqueued = input.yield(event) else { throw DriveError.write }
    }

    public func close() async throws {
        input.finish()
        try await output.value
    }
}

