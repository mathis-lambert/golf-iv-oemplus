import Darwin
import Foundation
import GolfCore

/// Text collected until the ">" prompt.
struct PromptBuffer {
    private(set) var bytes = [UInt8]()
    mutating func add(_ more: some Sequence<UInt8>) { bytes += more }
    mutating func clear() { bytes = [] }
    mutating func take() -> String? {
        guard let end = bytes.firstIndex(of: 0x3E) else { return nil }
        defer { bytes.removeSubrange(...end) }
        return String(decoding: bytes[..<end], as: UTF8.self)
    }
}

/// ELM327 on a serial port: USB cable, or Bluetooth adapter paired with the Mac.
public actor SerialELM: ELMTransport {
    private let queue = DispatchSerialQueue(label: "fr.golfiv.elm")
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
    private let path: String
    private var fd: Int32 = -1
    private var buffer = PromptBuffer()
    /// Genuine chips leave the factory at 38400, copies often use another speed.
    static let speeds = [38_400, 115_200, 9_600, 57_600, 230_400]

    public init(path: String) { self.path = path }
    deinit { if fd >= 0 { Darwin.close(fd) } }

    public func open() throws {
        close()
        for speed in Self.speeds {
            try Task.checkCancellation()
            try connect(speed)
            // The first request stops whatever runs, the second one is answered. An empty line would repeat the last command.
            for _ in 0..<2 {
                if let answer = try? exchange("ATI", timeout: .milliseconds(900)), answer.uppercased().contains("ELM") { return }
            }
            close()
        }
        throw LinkError.notELM
    }

    private func connect(_ speed: Int) throws {
        fd = Darwin.open(path, O_RDWR | O_NOCTTY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)
        guard fd >= 0 else { throw LinkError.unplugged }
        var config = termios()
        guard ioctl(fd, TIOCEXCL) == 0, tcgetattr(fd, &config) == 0 else { throw LinkError.unplugged }
        cfmakeraw(&config)
        config.c_cflag = tcflag_t(CS8 | CLOCAL | CREAD)
        guard cfsetspeed(&config, speed_t(speed)) == 0, tcsetattr(fd, TCSANOW, &config) == 0 else { throw LinkError.unsupported }
        tcflush(fd, TCIOFLUSH)
        buffer.clear()
    }

    public func exchange(_ command: String, timeout: Duration) throws -> String {
        guard fd >= 0 else { throw LinkError.unplugged }
        tcflush(fd, TCIFLUSH)
        buffer.clear()
        let bytes = Array((command + "\r").utf8)
        guard Darwin.write(fd, bytes, bytes.count) == bytes.count else { throw LinkError.unplugged }
        let end = ContinuousClock.now.advanced(by: timeout)
        var chunk = [UInt8](repeating: 0, count: 256)
        while true {
            if let text = buffer.take() { return text }
            try Task.checkCancellation()
            guard ContinuousClock.now < end else { throw LinkError.timeout }
            var state = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&state, 1, 50)
            if ready == 0 || (ready < 0 && errno == EINTR) { continue }
            guard ready > 0, state.revents & Int16(POLLHUP | POLLERR | POLLNVAL) == 0 else { throw LinkError.unplugged }
            let count = Darwin.read(fd, &chunk, chunk.count)
            if count > 0 { buffer.add(chunk[..<count]) } else if count == 0 || (errno != EAGAIN && errno != EINTR) { throw LinkError.unplugged }
        }
    }

    public func close() {
        if fd >= 0 { Darwin.close(fd) }
        fd = -1
    }
}
