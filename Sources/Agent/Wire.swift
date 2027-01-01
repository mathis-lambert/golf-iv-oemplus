import Foundation

/// A call on its way to the app.
public struct Request: Codable, Sendable {
    public var version = 1
    public let command: String
    public let arguments: [String: [String]]
    public init(_ command: String, _ arguments: [String: [String]]) {
        self.command = command
        self.arguments = arguments
    }
}

/// A file of the user's own folder, not a network port: nothing outside this Mac, and no other user of it, can knock.
/// One call per connection. Request and answer are one line each, the answer starts with its exit code.
public enum Wire {
    /// GOLFIV_DATA moves the folder for the checks, like in the app.
    public static var path: String {
        let folder = ProcessInfo.processInfo.environment["GOLFIV_DATA"].map { URL(filePath: $0, directoryHint: .isDirectory) }
            ?? URL.applicationSupportDirectory.appending(path: "GolfIV", directoryHint: .isDirectory)
        return folder.appending(path: "golfiv.sock").path
    }
    static let limit = 1 << 20
    public static let closedMessage = "Golf IV n’est pas ouverte."

    /// Opens a socket and gives its address to `use`. -1 when it failed.
    static func socket(_ path: String, _ use: (Int32, UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32 {
        var address = sockaddr_un()
        let bytes = Array(path.utf8), room = MemoryLayout.size(ofValue: address.sun_path)
        guard bytes.count < room else { errno = ENAMETOOLONG; return -1 }
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        let line = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard line >= 0 else { return -1 }
        var on: Int32 = 1
        setsockopt(line, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(line, F_SETFD, FD_CLOEXEC)
        let done = withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { use(line, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        guard done == 0 else { let reason = errno; close(line); errno = reason; return -1 }
        return line
    }
    static func send(_ text: String, _ line: Int32) -> Bool {
        var rest = Data((text + "\n").utf8)
        while !rest.isEmpty {
            let count = rest.withUnsafeBytes { write(line, $0.baseAddress, $0.count) }
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return false }
            rest.removeFirst(count)
        }
        return true
    }
    /// Up to the end of the line. Nil when the other side left first.
    static func receive(_ line: Int32, limit: Int) -> String? {
        var data = Data(), buffer = [UInt8](repeating: 0, count: 65_536)
        while data.count <= limit {
            let count = read(line, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return nil }
            data.append(contentsOf: buffer.prefix(count))
            if data.last == 10 { return String(decoding: data.dropLast(), as: UTF8.self) }
        }
        return nil
    }

    /// The app is there and listens.
    public static var answers: Bool {
        let line = socket(path, connect)
        guard line >= 0 else { return false }
        close(line)
        return true
    }

    /// Sends one call and waits for its answer, as long as it takes: a scan lasts minutes, an owner thinks.
    public static func call(_ request: Request, path: String = path) throws(Refusal) -> (exit: Int32, answer: String) {
        let line = socket(path, connect)
        guard line >= 0 else { throw Refusal(.unreachable, closedMessage, hint: "Ouvre l’app, puis relance la commande.") }
        defer { close(line) }
        guard let text = try? JSONEncoder().encode(request), send(String(decoding: text, as: UTF8.self), line), let answer = receive(line, limit: 64 << 20),
            let space = answer.firstIndex(of: " "), let exit = Int32(answer[..<space])
        else { throw Refusal(.unreachable, "Golf IV a fermé la liaison avant de répondre.", hint: "L’app a peut-être été quittée. Vérifie l’état avec « golfiv status ».") }
        return (exit, String(answer[answer.index(after: space)...]))
    }
}

/// Door of the app for the command line.
public final class Listener: @unchecked Sendable {
    public typealias Handler = @Sendable (Request) async -> Result<JSON, Refusal>
    private let line: Int32
    private let path: String
    private let queue = DispatchQueue(label: "fr.golfiv.agent", attributes: .concurrent)
    private let source: DispatchSourceRead

    /// Nil when another copy of the app already answers, or when the file cannot be created.
    public init?(path: String = Wire.path, handler: @escaping Handler) {
        let taken = Wire.socket(path, connect)
        guard taken < 0 else { close(taken); return nil }
        // Left by an app that was killed.
        unlink(path)
        let line = Wire.socket(path) { line, address, size in bind(line, address, size) == 0 && chmod(path, 0o600) == 0 ? listen(line, 16) : -1 }
        guard line >= 0 else { return nil }
        self.line = line
        self.path = path
        source = DispatchSource.makeReadSource(fileDescriptor: line, queue: queue)
        source.setEventHandler { [queue] in
            let guest = accept(line, nil, nil)
            guard guest >= 0 else { return }
            queue.async { Self.serve(guest, queue, handler) }
        }
        source.setCancelHandler { close(line) }
        source.resume()
    }
    public func stop() {
        guard !source.isCancelled else { return }
        unlink(path)
        source.cancel()
    }

    private static func serve(_ line: Int32, _ queue: DispatchQueue, _ handler: @escaping Handler) {
        var user = uid_t(), group = gid_t(), on: Int32 = 1, patience = timeval(tv_sec: 5, tv_usec: 0)
        guard getpeereid(line, &user, &group) == 0, user == getuid() else { close(line); return }
        setsockopt(line, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(line, SOL_SOCKET, SO_RCVTIMEO, &patience, socklen_t(MemoryLayout<timeval>.size))
        guard let text = Wire.receive(line, limit: Wire.limit) else { close(line); return }
        guard let request = try? JSONDecoder().decode(Request.self, from: Data(text.utf8)), request.version == 1 else {
            _ = Wire.send("\(Refusal.Kind.usage.exit) " + Refusal(.usage, "Demande illisible. La commande et l’app n’ont peut-être pas la même version.").json.written(), line)
            close(line)
            return
        }
        // A caller that leaves takes its question back: nobody must accept an action no one waits for.
        let watch = DispatchSource.makeReadSource(fileDescriptor: line, queue: queue)
        let work = Task {
            let answer = switch await handler(request) {
            case .success(let json): "0 " + json.written()
            case .failure(let refusal): "\(refusal.kind.exit) " + refusal.json.written()
            }
            _ = Wire.send(answer, line)
            watch.cancel()
        }
        watch.setEventHandler { work.cancel(); watch.cancel() }
        // Closed once, when both the answer and the watch are over.
        watch.setCancelHandler { Task { await work.value; close(line) } }
        watch.resume()
    }
}
