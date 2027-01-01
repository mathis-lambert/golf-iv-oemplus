import Darwin
import GolfCore
import IOKit.serial

/// FTDI serial port used as a K-line, 8N1 without flow control.
final class Serial: KLinePort {
    private let fd: Int32
    private var original = termios()
    private var baud = 9_600

    init(_ path: String) throws {
        fd = open(path, O_RDWR | O_NOCTTY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)
        guard fd >= 0 else { throw LinkError.unplugged }
        guard ioctl(fd, TIOCEXCL) == 0, tcgetattr(fd, &original) == 0 else { throw LinkError.unplugged }
        try set(baud: baud)
        // DTR on and RTS off, as other KKL software does. Optional, a pseudo-terminal has neither.
        var dtr = TIOCM_DTR
        var rts = TIOCM_RTS
        _ = ioctl(fd, TIOCMBIS, &dtr)
        _ = ioctl(fd, TIOCMBIC, &rts)
    }

    deinit {
        if fd >= 0 {
            _ = ioctl(fd, TIOCCBRK)
            if original.c_cflag != 0 { tcsetattr(fd, TCSANOW, &original) }
            close(fd)
        }
    }

    private func set(baud: Int) throws {
        var config = original
        cfmakeraw(&config)
        config.c_cflag = tcflag_t(CS8 | CLOCAL | CREAD)
        // 10400 is not a termios speed, IOKit sets it afterwards.
        let standard = baud == 10_400 ? 9_600 : baud
        guard cfsetspeed(&config, speed_t(standard)) == 0, tcsetattr(fd, TCSANOW, &config) == 0
        else { throw LinkError.unsupported }
        if baud != standard {
            var speed = speed_t(baud)
            guard ioctl(fd, 0x8008_5402 /* IOSSIOSPEED */, &speed) == 0 else { throw LinkError.unsupported }
        }
        // Asks for received bytes every millisecond. Drivers may ignore it, timings do not depend on it.
        var latency: UInt = 1_000
        _ = ioctl(fd, 0x8008_5400 /* IOSSDATALAT */, &latency)
        self.baud = baud
    }

    func spacing(_ microseconds: UInt32) { usleep(microseconds) }
    func discard() {
        spacing(KLineTiming.request)
        tcflush(fd, TCIFLUSH)
    }

    /// One byte to the cable alone. Without 12 V from the diagnostic socket there is no echo.
    func checkEcho() throws {
        tcflush(fd, TCIOFLUSH)
        do { try transmit(0xFF) } catch LinkError.timeout { throw LinkError.power }
    }

    func wake(_ address: UInt8, baud: Int) throws -> UInt8 {
        try set(baud: baud)
        spacing(KLineTiming.idle)
        defer { _ = ioctl(fd, TIOCCBRK) }
        let start = ContinuousClock.now
        for (index, high) in KLine.bits(address).enumerated() {
            try Task.checkCancellation()
            guard ioctl(fd, high ? TIOCCBRK : TIOCSBRK) == 0 else { throw LinkError.unplugged }
            let end = start.advanced(by: .milliseconds(200 * (index + 1)))
            wait(until: end)
            // A late bit would call another address.
            guard ContinuousClock.now < end.advanced(by: .milliseconds(10)) else { throw LinkError.timeout }
        }
        // Drops the echo of the address.
        tcflush(fd, TCIFLUSH)
        let limit = ContinuousClock.now.advanced(by: .milliseconds(Int(KLineTiming.sync)))
        while true {
            let value = try byte(until: limit)
            if value != 0 { return value }
        }
    }

    private func wait(until end: ContinuousClock.Instant) {
        let left = ContinuousClock.now.duration(to: end) / .microseconds(1)
        if left > 0 { usleep(UInt32(left)) }
    }

    func byte(timeout: Int32) throws -> UInt8 {
        try byte(until: ContinuousClock.now.advanced(by: .milliseconds(Int(timeout))))
    }

    private func byte(until end: ContinuousClock.Instant) throws -> UInt8 {
        while true {
            try Task.checkCancellation()
            let left = ContinuousClock.now.duration(to: end) / .milliseconds(1)
            guard left > 0 else { throw LinkError.timeout }
            var state = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let count = poll(&state, 1, Int32(min(50, left.rounded(.up))))
            if count == 0 || (count < 0 && errno == EINTR) { continue }
            guard count > 0, state.revents & Int16(POLLHUP | POLLERR | POLLNVAL) == 0 else {
                throw LinkError.unplugged
            }
            var value: UInt8 = 0
            let read = Darwin.read(fd, &value, 1)
            if read == 1 { return value }
            guard read < 0, errno == EAGAIN || errno == EINTR else { throw LinkError.unplugged }
        }
    }

    private func write(_ value: UInt8) throws {
        var b = value
        guard Darwin.write(fd, &b, 1) == 1 else { throw LinkError.unplugged }
    }

    func transmit(_ value: UInt8) throws {
        try write(value)
        guard try byte(timeout: KLineTiming.key) == value else { throw LinkError.echo }
    }

    /// Paced by the clock. Waiting for each echo would add the USB latency to every gap.
    func transmit(_ frame: [UInt8], gap: UInt32) throws {
        let step = Duration.microseconds(Int(gap) + 10_000_000 / baud)
        let start = ContinuousClock.now
        for (index, value) in frame.enumerated() {
            wait(until: start + step * index)
            try write(value)
        }
        for value in frame {
            guard try byte(timeout: KLineTiming.key) == value else { throw LinkError.echo }
        }
    }
}
