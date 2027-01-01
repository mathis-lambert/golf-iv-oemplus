import Darwin
import Foundation
import GolfCore
import Testing

@testable import Connectors

/// A control unit that answers at one speed only.
private final class FakeUnit: KLinePort {
    let speed: Int
    let garbled: UInt8
    var replies: [UInt8]
    var sent = [UInt8]()
    var tried = [Int]()
    var silences = 0

    init(speed: Int, garbled: UInt8 = 0x95, silences: Int = 0, _ replies: [UInt8]) {
        self.speed = speed
        self.garbled = garbled
        self.silences = silences
        self.replies = replies
    }
    func wake(_ address: UInt8, baud: Int) throws -> UInt8 {
        tried.append(baud)
        if silences > 0 {
            silences -= 1
            throw LinkError.timeout
        }
        return baud == speed ? 0x55 : garbled
    }
    func byte(timeout: Int32) throws -> UInt8 {
        guard !replies.isEmpty else { throw LinkError.timeout }
        return replies.removeFirst()
    }
    func transmit(_ value: UInt8) { sent.append(value) }
    func transmit(_ frame: [UInt8], gap: UInt32) { sent += frame }
    func spacing(_ microseconds: UInt32) {}
    func discard() {}
}

@Test func protocolsFollowTheKeyBytes() {
    #expect(KLineProtocol(0x01, 0x8A) == .keyword1281)
    #expect(KLineProtocol(0x08, 0x08) == .iso9141)
    #expect(KLineProtocol(0x94, 0x94) == .iso9141)
    #expect(KLineProtocol(0xEF, 0x8F) == .keyword2000)
    #expect(KLineProtocol(0x01, 0x01) == nil)
    #expect(KLine.oddParity(0x17) == 0x97 && KLine.oddParity(0x46) == 0x46 && KLine.oddParity(1) == 1)
}

@Test func speedIsFoundWithoutSettings() throws {
    let unit = FakeUnit(speed: 9_600, [0x01, 0x8A])
    let link = try KLine.open(unit, address: 0x97, rates: KLine.rates)
    #expect(link.kind == .keyword1281 && link.baud == 9_600)
    #expect(unit.tried == [10_400, 9_600] && unit.sent == [0x75])

    let late = FakeUnit(speed: 10_400, silences: 1, [0x08, 0x08, 0xCC])
    #expect(try KLine.open(late, address: KLine.obd, rates: [10_400]).kind == .iso9141)
    #expect(late.sent == [0xF7])

    let absent = FakeUnit(speed: 10_400, silences: 9, [])
    #expect(throws: LinkError.silent) { try KLine.open(absent, address: 1, rates: KLine.rates) }
    #expect(absent.tried.count == 2)
    let foreign = FakeUnit(speed: 0, [])
    #expect(throws: LinkError.speed) { try KLine.open(foreign, address: 1, rates: KLine.rates) }
    #expect(foreign.tried == KLine.rates)
    let wrongAddress = FakeUnit(speed: 10_400, [0xEF, 0x8F, 0x00])
    #expect(throws: LinkError.sequence) { try KLine.open(wrongAddress, address: 1, rates: KLine.rates) }
}

@Test func repeatedSynchronisationIsAnswered() throws {
    let unit = FakeUnit(speed: 0, [0x55, 0x01, 0x8A, 3, 1, 9, 3])
    #expect(try KeywordWire(unit).receive() == Block(1, 9))
    #expect(unit.sent == [0x75, 252, 254, 246])
}

private func answer(_ payload: [UInt8]) -> [UInt8] {
    let head: [UInt8] = payload.count < 64
        ? [0x80 | UInt8(payload.count), 0xF1, 1] : [0x80, 0xF1, 1, UInt8(payload.count)]
    let frame = head + payload
    return frame + [frame.reduce(0, &+)]
}

@Test func keyword2000ReadsIdentityAndFaults() throws {
    let name = [UInt8]("038906019 1,9l R4 EDC".utf8) + [UInt8](repeating: 0, count: 50)
    let unit = FakeUnit(speed: 0, answer([0x7F, 0x1A, 0x78]) + answer([0x5A, 0x9B] + name) + answer([0x50, 0x89])
        + answer([0x58, 3, 0x45, 0x67, 0x63, 0x45, 0x67, 0x23, 0x01, 0x01, 0x60]) + answer([0xC2]))
    let reading = try KWP2000.read(.engine, via: unit)
    #expect(reading.identity == "038906019 1,9l R4 EDC")
    #expect(reading.faults == ["17767 · statut 23", "17767 · statut A3", "16485 · statut 23"])
    #expect(reading.coding == nil)
    #expect(unit.sent == [0x82, 1, 0xF1, 0x1A, 0x9B, 0x29] + [0x82, 1, 0xF1, 0x10, 0x89, 0x0D]
        + [0x84, 1, 0xF1, 0x18, 2, 0xFF, 0, 0x8F] + [0x81, 1, 0xF1, 0x82, 0xF5])

    let refused = FakeUnit(speed: 0, answer([0x5A, 0x9B, 65]) + answer([0x7F, 0x10, 0x12]) + answer([0x7F, 0x18, 0x11]))
    #expect(try KWP2000.read(.engine, via: refused).faults == nil)
    var broken = answer([0x5A, 0x9B, 65])
    broken[4] ^= 1
    #expect(throws: LinkError.malformed) { try KWP2000.read(.engine, via: FakeUnit(speed: 0, broken)) }
}

/// A pseudo-terminal that echoes like a KKL cable, with the 16 ms an FTDI chip may add.
private final class Cable: @unchecked Sendable {
    let path: String
    private let master: Int32
    private let lock = NSLock()
    private var times = [ContinuousClock.Instant]()
    var arrivals: [ContinuousClock.Instant] { lock.withLock { times } }

    init(echo: Bool = true, altered: Bool = false) throws {
        master = posix_openpt(O_RDWR | O_NOCTTY)
        try #require(master >= 0 && grantpt(master) == 0 && unlockpt(master) == 0)
        path = String(cString: ptsname(master))
        let fd = master
        Thread.detachNewThread { [self] in
            var value: UInt8 = 0
            while Darwin.read(fd, &value, 1) == 1 {
                lock.withLock { times.append(.now) }
                guard echo else { continue }
                let reply = altered ? value ^ 1 : value
                DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + .milliseconds(16)) {
                    var b = reply
                    _ = Darwin.write(fd, &b, 1)
                }
            }
        }
    }
    deinit { close(master) }
}

@Test func requestGapsIgnoreCableLatency() throws {
    let cable = try Cable()
    let port = try Serial(cable.path)
    try port.checkEcho()
    let first = cable.arrivals.count
    try port.transmit([0x68, 0x68, 0x68, 0x68, 0x68, 0x68], gap: KLineTiming.requestByte)
    let times = cable.arrivals[first...]
    #expect(times.count == 6)
    let total = times.first!.duration(to: times.last!)
    // Five gaps. P4 allows 5 to 20 ms each, waiting for echoes would need 80 ms and more.
    #expect(total > .milliseconds(24) && total < .milliseconds(75), "\(total)")
}

@Test func missingOrAlteredEchoIsNamed() throws {
    let unpowered = try Cable(echo: false)
    #expect(throws: LinkError.power) { try Serial(unpowered.path).checkEcho() }
    let disturbed = try Cable(altered: true)
    #expect(throws: LinkError.echo) { try Serial(disturbed.path).transmit(0x33) }
}

@Test func portListIsAvailableAtOnce() async {
    var changes = Ports.changes().makeAsyncIterator()
    #expect(await changes.next() == Ports.available())
}
