import Foundation
import GolfCore
import Network

/// ELM327 that opens its own Wi-Fi network, usually at 192.168.0.10:35000. Only the address given by the owner is contacted.
public actor NetworkELM: ELMTransport {
    private let host: String
    private let port: UInt16
    private var connection: NWConnection?
    private var buffer = PromptBuffer()

    public init?(address: String) {
        let parts = address.split(separator: ":")
        guard parts.count == 2, !parts[0].isEmpty, let port = UInt16(parts[1]), port > 0 else { return nil }
        host = String(parts[0])
        self.port = port
    }

    public func open() async throws {
        close()
        try Task.checkCancellation()
        let options = NWProtocolTCP.Options()
        options.connectionTimeout = 5
        options.noDelay = true
        let line = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port)!, using: NWParameters(tls: nil, tcp: options))
        connection = line
        let once = Once()
        try await withTaskCancellationHandler {
            try await limit(.seconds(7)) {
                try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
                    once.wait(done)
                    line.stateUpdateHandler = { state in
                        switch state {
                        case .ready: once.resume(nil)
                        case .failed, .waiting, .cancelled: once.resume(LinkError.unplugged)
                        default: break
                        }
                    }
                    line.start(queue: .global(qos: .userInitiated))
                }
            } giveUp: { line.cancel(); once.resume(LinkError.unplugged) }
        } onCancel: { line.cancel(); once.resume(LinkError.unplugged) }
    }

    public func exchange(_ command: String, timeout: Duration) async throws -> String {
        guard let connection else { throw LinkError.unplugged }
        buffer.clear()
        let end = ContinuousClock.now.advanced(by: timeout)
        connection.send(content: Data((command + "\r").utf8), completion: .contentProcessed { _ in })
        while true {
            if let text = buffer.take() { return text }
            try Task.checkCancellation()
            let left = ContinuousClock.now.duration(to: end)
            guard left > .zero else { throw LinkError.timeout }
            let data: Data
            do {
                data = try await limit(left) {
                    try await withCheckedThrowingContinuation { (done: CheckedContinuation<Data, any Error>) in
                        connection.receive(minimumIncompleteLength: 1, maximumLength: 1024) { data, _, finished, error in
                            if let data, !data.isEmpty { done.resume(returning: data) } else { done.resume(throwing: error == nil && !finished ? LinkError.timeout : LinkError.unplugged) }
                        }
                    }
                } giveUp: { connection.cancel() }
            } catch LinkError.timeout {
                // A pending read cannot be taken back: the connection starts again next time.
                close()
                throw LinkError.unplugged
            }
            buffer.add(data)
        }
    }

    public func close() {
        connection?.cancel()
        connection = nil
    }
}

/// Resumes a continuation a single time, whatever the number of calls, even when the first one comes before it.
final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done: CheckedContinuation<Void, any Error>?
    private var result: Result<Void, any Error>?
    func wait(_ next: CheckedContinuation<Void, any Error>) {
        let known = lock.withLock { if result == nil { done = next }; return result }
        if let known { next.resume(with: known) }
    }
    func resume(_ error: (any Error)?) {
        let next: Result<Void, any Error> = error.map { .failure($0) } ?? .success(())
        let waiting = lock.withLock {
            if result == nil { result = next }
            defer { done = nil }
            return done
        }
        waiting?.resume(with: next)
    }
}

/// `giveUp` has to end the job, since callbacks do not hear about cancellation.
func limit<T: Sendable>(_ time: Duration, _ job: @escaping @Sendable () async throws -> T, giveUp: @escaping @Sendable () -> Void = {}) async throws -> T {
    try await withTaskCancellationHandler {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await job() }
            group.addTask {
                try await Task.sleep(for: time)
                giveUp()
                throw LinkError.timeout
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    } onCancel: { giveUp() }
}
