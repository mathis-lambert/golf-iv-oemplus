import Darwin
import Foundation
import Testing
@testable import Connectors
@testable import GolfCore

/// EDC16-like unit. `lose` drops the answer (not the effect) of requests starting with it.
private final class ECU: KLineBytes, @unchecked Sendable {
    var out = [UInt8](), sent = [[UInt8]](), running: [UInt8]?, lose: [UInt8]?
    let faults: [UInt8], home: UInt8
    init(faults: [UInt8] = [0x58, 0], home: UInt8 = 0x10) { self.faults = faults; self.home = home }
    func spacing(_ m: UInt32) {}
    func discard() { out = [] }
    func transmit(_ v: UInt8) {}
    func byte(timeout: Int32) throws -> UInt8 { try Task.checkCancellation(); guard !out.isEmpty else { throw LinkError.timeout }; return out.removeFirst() }
    func transmit(_ frame: [UInt8], gap: UInt32) throws {
        let r = try KWPFrame.parse(frame), p = r.payload
        guard r.target == home else { out = []; return }
        sent.append(p)
        var a: [UInt8] = [p[0] | 0x40] + p.dropFirst().prefix(1)
        switch p {
        case [0x1A, 0x9B]: a = [0x5A, 0x9B] + Array("038906012AB ".utf8) + Array("1234".utf8) + [3, 0, 0, 2, 0x78, 0x90, 0x32, 0xB2, 0xB2, 0x6E] + Array("X".utf8)
        case [0x18, 2, 0xFF, 0]: a = faults
        case _ where p.starts(with: [0x31, 0xB8]) && p.count == 4 && p[2...] != [0, 0]: running = Array(p[2...])
        case _ where p.starts(with: [0x32, 0xB8]): running = nil
        case [0x31, 0xBA, 1, 2]: a = [0x71, 0xBA, 1, 2, 3, 3, 1, 1]
        case _ where p[0] == 0x21: a = [0x61, p[1], 1, 50, 90]
        default: break
        }
        if let lose, p.starts(with: lose) { self.lose = nil; return }
        out = try KWPFrame(0xF1, r.target, a).encoded()
    }
}

@Test func readingAnythingElseStopsTheOutput() throws {
    let ecu = ECU()
    let unit = try KWP2000(ecu, module: .engine)
    unit.probe()
    _ = try unit.actuate()
    _ = try unit.group(1)
    for _ in 0..<20 { try unit.pulse() }
    #expect(ecu.running == nil)
}
@Test func aRoutineWhoseAnswerWasLostIsStopped() throws {
    let ecu = ECU()
    let unit = try KWP2000(ecu, module: .engine)
    unit.probe()
    ecu.lose = [0x31, 0xB8, 1, 2]
    #expect(throws: LinkError.timeout) { try unit.actuate() }
    unit.close()
    #expect(ecu.running == nil)
}
@Test func aScanStartsNoRoutine() throws {
    let ecu = ECU(home: 2)
    _ = try KWP2000.read(.gearbox, via: ecu)
    #expect(!ecu.sent.contains { $0[0] == 0x31 }, "\(ecu.sent.map(\.hex))")
}
@Test func onlyTheEngineSpeaksInPublicCodes() throws {
    let unit = try KWP2000(ECU(faults: [0x58, 1, 0x01, 0x22, 0x60], home: 2), module: .gearbox)
    #expect(try unit.faults().first?.code == 0x0122)
}

private final class Script: BlockLink {
    var replies: [Block], sent = [Block]()
    init(_ r: [Block]) { replies = r }
    func receive() throws -> Block { guard !replies.isEmpty else { throw LinkError.timeout }; return replies.removeFirst() }
    func send(_ b: Block) { sent.append(b) }
}
@Test func noCodingWithoutItsCopy() throws {
    let link = Script([Block(1, 0xF6, [65]), Block(3, 9), Block(5, 0xF6, [65]), Block(7, 0xF6, [0, 0, 14, 0, 0]), Block(9, 9)])
    let unit = try KeywordSession(link)
    #expect(throws: WriteError.workshop) { try unit.backup(.comfort, for: [.coding(7)], demo: false) }
    #expect(!unit.capabilities.contains(.coding) && !unit.capabilities.contains(.login))
    #expect(throws: (any Error).self) { try unit.apply(.coding(7), to: .comfort, expecting: unit.identity) }
    #expect(!link.sent.contains { $0.title == BlockTitle.coding }, "\(link.sent.map { (try? $0.encoded().hex) ?? "" })")
}
@Test func noValueSavedWithAMadeUpWorkshopCode() throws {
    let link = Script([Block(1, 0xF6, [65]), Block(3, 9), Block(5, 0xE6, [3, 0, 1])])
    let unit = try KeywordSession(link)
    _ = try? unit.saveAdaptation(3, 1)
    #expect(!link.sent.contains { $0.title == BlockTitle.saveAdaptation }, "\(link.sent.last!.data)")
}

/// Real ELM behaviour: an empty line repeats the last command (data sheet v2.0, page 11).
private actor Chip: ELMTransport {
    var last = "", car = [String](), opened = 0, open_ = false, slow: Duration
    init(slow: Duration = .zero) { self.slow = slow }
    func open() async throws { opened += 1; open_ = true }
    func close() { open_ = false }
    func exchange(_ c: String, timeout: Duration) async throws -> String {
        let gen = opened
        if slow > .zero { try await Task.sleep(for: slow) }
        guard open_, gen == opened else { throw LinkError.unplugged }
        let command = c.isEmpty ? last : c
        last = command
        if command == "ATI" { return "ELM327 v1.5\r\r" }
        if command.hasPrefix("AT") { return "OK\r\r" }
        car.append(command)
        if command == "0100" { return "41 00 98 3F 80 10\r\r" }
        if command == "04" { return car.filter { $0 == "04" }.count == 1 ? "7F 04 22\r\r" : "44\r\r" }
        return "NO DATA\r\r"
    }
}
@Test func anErasureIsNeverRepeated() async throws {
    let chip = Chip()
    let box = ELM327(chip)
    await #expect(throws: LinkError.refused) { try await box.clearOBD() }
    await box.close()
    _ = try await box.identify()
    let car = await chip.car
    #expect(car.filter { $0 == "04" }.count == 1, "\(car)")
}
@Test func twoJobsShareTheAdapter() async throws {
    let box = ELM327(Chip(slow: .milliseconds(20)))
    let first = Task { try await box.identify() }
    try await Task.sleep(for: .milliseconds(50))
    let second = Task { try await box.startOBD() }
    let a = await first.result, b = await second.result
    #expect(throws: Never.self) { _ = try a.get() }
    #expect(throws: Never.self) { try b.get() }
}

/// Local TCP adapter. Ignores an empty line.
private func adapter() throws -> UInt16 {
    let s = socket(AF_INET, SOCK_STREAM, 0)
    var a = sockaddr_in(); a.sin_family = sa_family_t(AF_INET); a.sin_addr.s_addr = inet_addr("127.0.0.1")
    var n = socklen_t(MemoryLayout<sockaddr_in>.size)
    try withUnsafeMutablePointer(to: &a) { p in try p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        try #require(bind(s, $0, n) == 0 && listen(s, 5) == 0 && getsockname(s, $0, &n) == 0) } }
    Thread.detachNewThread {
        while case let c = accept(s, nil, nil), c >= 0 {
            Thread.detachNewThread {
                var b: UInt8 = 0, line = ""
                while read(c, &b, 1) == 1 {
                    if b != 13 { line.append(Character(UnicodeScalar(b))); continue }
                    if !line.isEmpty { let r = Array((line == "ATI" ? "ELM327 v1.5\r\r>" : "OK\r\r>").utf8); _ = write(c, r, r.count) }
                    line = ""
                }
            }
        }
    }
    return UInt16(bigEndian: a.sin_port)
}
@Test func wifiAdapterNamesItself() async throws {
    let box = ELM327(try #require(NetworkELM(address: "127.0.0.1:\(try adapter())")))
    #expect(try await box.identify() == "ELM327 V1.5")
}
@Test func wifiOpeningEndsWhenCancelled() async throws {
    let net = try #require(NetworkELM(address: "127.0.0.1:\(try adapter())"))
    let flag = Flag()
    let t = Task { withUnsafeCurrentTask { $0?.cancel() }; try? await net.open(); await flag.set() }
    _ = t
    try await Task.sleep(for: .seconds(1))
    #expect(await flag.done, "open never returns")
}
private actor Flag { var done = false; func set() { done = true } }

/// Engine and gearbox on one line, through the real Serial on a pseudo-terminal.
@Test func theGearboxMayAnswerToo() throws {
    let m = posix_openpt(O_RDWR | O_NOCTTY)
    try #require(m >= 0 && grantpt(m) == 0 && unlockpt(m) == 0)
    let path = String(cString: ptsname(m))
    let port = try Serial(path)
    Thread.detachNewThread {
        var b: UInt8 = 0, got = [UInt8]()
        while read(m, &b, 1) == 1 {
            _ = write(m, &b, 1)
            got.append(b)
            guard got.count == 6 else { continue }
            let pid = got[4]; got = []
            let data: [UInt8] = pid == 0x0C ? [0x1F, 0x40] : [0x98, 0x3F, 0x80, 0x10]
            for source in [UInt8(0x10), 0x18] {
                usleep(30_000)
                var f = [0x48, 0x6B, source, 0x41, pid] + data
                f.append(f.reduce(0, &+))
                _ = write(m, f, f.count)
            }
        }
    }
    let line = try OBDLine(port, kind: .iso9141)
    #expect(try line.ask([1, 0]).count == 1)
    #expect(throws: Never.self) { _ = try line.ask([1, 1]) }
    #expect(throws: Never.self) { _ = try line.ask([1, 0x0C]) }
}

@Test func anUnknownFieldKeepsTheSession() throws {
    let unit = try KeywordSession(Script([Block(1, 0xF6, [65]), Block(3, 9), Block(5, 0xE7, [0x3F, 4, 65, 66, 67, 68, 1])]))
    do { _ = try unit.group(80) } catch { #expect(error as? LinkError != .malformed) }
}
@Test func oddDigitsAreRefused() {
    #expect(throws: LinkError.malformed) { try ELMReply.messages("４１ 00", to: "0100") }
}

@Test func anAcceptedCodeMayChangeTheCoding() throws {
    let link = Script([Block(1, 0xF6, [65]), Block(3, 0xF6, [0, 0, 14, 0, 9]), Block(5, 9), Block(7, 9), Block(9, 0xF6, [66]), Block(11, 0xF6, [0, 0, 16, 0, 9]), Block(13, 9)])
    let unit = try KeywordSession(link)
    #expect(unit.coding == 7)
    try unit.login(11_463)
    #expect(unit.coding == 8 && unit.workshop == 9 && unit.identity == "A")
    // A control unit that does not repeat itself has no known coding left, so nothing is coded over it.
    let silent = try KeywordSession(Script([Block(1, 0xF6, [65]), Block(3, 0xF6, [0, 0, 14, 0, 9]), Block(5, 9), Block(7, 9), Block(9, 0x0A)]))
    try silent.login(11_463)
    #expect(silent.coding == nil && silent.workshop == 9)
}

@Test func anOutputTestEndsWithTheSession() throws {
    let unit = try KeywordSession(Script([Block(1, 0xF6, [65]), Block(3, 9), Block(5, 0xF5, [2, 0x72]), Block(7, 9)]))
    #expect(unit.stop())
    #expect(try unit.actuate() == 0x0272 && !unit.stop())
    #expect(try unit.actuate() == nil && unit.stop())
}
