import Foundation

/// Carries text to an ELM327 and back. One command at a time, the answer ends with the ">" prompt.
public protocol ELMTransport: Actor {
    func open() async throws
    func exchange(_ command: String, timeout: Duration) async throws -> String
    func close() async
}

/// Text of an ELM327, whatever the options it accepted: echo, spaces, line feeds and search messages are all tolerated.
public enum ELMReply {
    public static func lines(_ text: String, to command: String) -> [String] {
        let asked = command.uppercased().filter { !$0.isWhitespace }
        var list = text.uppercased().replacingOccurrences(of: "\0", with: "")
            .components(separatedBy: CharacterSet(charactersIn: "\r\n>"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if let first = list.first, first.filter({ !$0.isWhitespace }) == asked { list.removeFirst() }
        return list
    }

    /// Hexadecimal messages, or the reason why there is none.
    public static func messages(_ text: String, to command: String) throws -> [[UInt8]] {
        var found = [[UInt8]]()
        for var line in lines(text, to: command) {
            // The first request also shows how the bus was found, sometimes on the line of the answer.
            for noise in ["SEARCHING...", "SEARCHING"] { line = line.replacingOccurrences(of: noise, with: "") }
            if let range = line.range(of: "BUS INIT:") {
                line = String(line[range.upperBound...]).replacingOccurrences(of: ".", with: "").trimmingCharacters(in: .whitespaces)
                if line.hasPrefix("OK") { line.removeFirst(2) }
            }
            line = line.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line == "OK" { continue }
            if line.contains("HEALTH360") { throw LinkError.proprietary }
            if line.contains("NO DATA") { throw LinkError.timeout }
            if line.contains("UNABLE") || line.contains("CONNECT") || line.hasPrefix("ERROR") || line.contains("BUS BUSY") { throw LinkError.bus }
            if line.contains("ERROR") || line.contains("BUFFER") || line.contains("STOPPED") || line.contains("<") { throw LinkError.malformed }
            if line == "?" { throw LinkError.unsupported }
            if line.hasPrefix("LV RESET") || line.hasPrefix("LP ALERT") || line.hasPrefix("ACT ALERT") { throw LinkError.timeout }
            let digits = line.filter { !$0.isWhitespace }
            guard digits.count.isMultiple(of: 2), digits.count >= 2, digits.allSatisfy(\.isHexDigit) else { throw LinkError.malformed }
            var bytes = [UInt8](), rest = digits[...]
            while !rest.isEmpty {
                guard let byte = UInt8(rest.prefix(2), radix: 16) else { throw LinkError.malformed }
                bytes.append(byte)
                rest = rest.dropFirst(2)
            }
            found.append(bytes)
        }
        guard !found.isEmpty else { throw LinkError.timeout }
        return found
    }

    public static func volts(_ text: String) -> Double? {
        lines(text, to: "ATRV").lazy.compactMap { Double($0.replacingOccurrences(of: "V", with: "").trimmingCharacters(in: .whitespaces)) }
            .first { (5...20).contains($0) }
    }
}

/// An ELM327 compatible adapter: generic diagnosis of the engine, over Bluetooth, USB or Wi-Fi.
public actor ELM327: CarLink {
    public nonisolated let features: Set<Feature> = [.drive, .checkup]
    private let transport: any ELMTransport
    private var ready = false
    private var name = ""
    private var talking = false

    public init(_ transport: any ELMTransport) { self.transport = transport }

    /// Settings a copy may not know. The reader of answers copes with any of them.
    private static let setup = ["ATE0", "ATL0", "ATS1", "ATH0", "ATAL", "ATAT1"]

    private func prepare() async throws {
        guard !ready else { return }
        try await transport.open()
        // Never an empty line: the chip would repeat its last command, which may be an erasure.
        // The first name asked also ends an unfinished command, the second one is answered.
        var greeting = ""
        for _ in 0..<2 {
            greeting = try await transport.exchange("ATI", timeout: .seconds(3))
            if greeting.uppercased().contains("ELM") { break }
        }
        guard greeting.uppercased().contains("ELM") else { throw LinkError.notELM }
        name = ELMReply.lines(greeting, to: "ATI").first { $0.contains("ELM") } ?? "ELM327"
        for command in Self.setup {
            let answer = try await transport.exchange(command, timeout: .seconds(2))
            if answer.uppercased().contains("HEALTH360") { throw LinkError.proprietary }
        }
        ready = true
    }

    public func identify() async throws -> String {
        try await guarded { try await self.prepare() }
        return name
    }

    public func voltage() async throws -> Double? {
        try await guarded {
            try await self.prepare()
            return ELMReply.volts(try await self.transport.exchange("ATRV", timeout: .seconds(2)))
        }
    }

    /// The Golf IV answers on its K-line: ISO 9141-2 first, then KWP2000 woken at 5 baud or by a pulse, and the search last.
    public func startOBD() async throws {
        try await guarded {
            try await self.prepare()
            guard !self.talking else { return }
            var last: any Error = LinkError.bus
            for bus in ["3", "4", "5", "0"] {
                try Task.checkCancellation()
                _ = try await self.transport.exchange("ATSP" + bus, timeout: .seconds(2))
                do {
                    _ = try OBD.supported(try await self.ask([1, 0], timeout: .seconds(bus == "0" ? 25 : 10)))
                    self.talking = true
                    return
                } catch let error as LinkError where !error.final { last = error }
            }
            throw last is LinkError ? LinkError.bus : last
        }
    }

    public func obd(_ request: [UInt8]) async throws -> [[UInt8]] {
        try await guarded {
            guard self.ready else { throw LinkError.closed }
            return try await self.ask(request, timeout: .seconds(6))
        }
    }

    private func ask(_ request: [UInt8], timeout: Duration) async throws -> [[UInt8]] {
        let command = request.map { String(format: "%02X", $0) }.joined()
        let reply = try await transport.exchange(command, timeout: timeout)
        do { return try ELMReply.messages(reply, to: command) } catch LinkError.bus {
            talking = false
            throw LinkError.bus
        }
    }

    /// One job at a time: an actor lets another call in at each await.
    private var taken = false
    private var waiting = [CheckedContinuation<Void, Never>]()
    private func take() async {
        guard taken else { taken = true; return }
        await withCheckedContinuation { waiting.append($0) }
    }
    private func give() { if waiting.isEmpty { taken = false } else { waiting.removeFirst().resume() } }

    /// A connector that has gone away starts from nothing next time.
    private func guarded<T: Sendable>(_ job: () async throws -> T) async throws -> T {
        await take()
        defer { give() }
        do { return try await job() } catch let error as LinkError where error.final {
            await close()
            throw error
        }
    }

    public func close() async {
        ready = false
        talking = false
        await transport.close()
    }

    // The byte by byte handshake of KW1281 is out of reach of an ELM327.
    public func open(_ module: Module) throws -> UnitInfo { throw LinkError.limited }
    public func run<T: Sendable>(_ job: @Sendable (any ControlUnit) throws -> T) throws -> T { throw LinkError.limited }
    public func read(_ module: Module) throws -> Reading { throw LinkError.limited }
}
