import Foundation

/// How the demonstration car is running.
public enum Scenario: String, CaseIterable, Sendable {
    case road = "Sur route"
    case idle = "Ralenti"
}

/// The demonstration car. Its control units speak real KW1281 blocks, so the app runs the code used with a cable.
public actor DemoCar: CarLink {
    public nonisolated var features: Set<Feature> { Set(Feature.allCases) }
    private var units = [Module: DemoUnit.Memory]()
    private var session: KeywordSession?
    private var current: DemoUnit?
    private let pace: Duration
    private var running = Scenario.idle
    private let start = Date()

    /// `pace` is the time given to each request. Zero in tests.
    public init(pace: Duration = .milliseconds(90)) { self.pace = pace }

    public func run(_ scenario: Scenario) { running = scenario; current?.scenario = scenario }

    public func open(_ module: Module) async throws -> UnitInfo {
        await close()
        try await Task.sleep(for: pace * 6)
        guard let memory = units[module] ?? DemoUnit.Memory.factory[module] else { throw LinkError.silent }
        let unit = DemoUnit(memory)
        unit.scenario = running
        let session = try KeywordSession(unit)
        current = unit
        self.session = session
        return session.info(module, transport: "Démonstration")
    }

    public func run<T: Sendable>(_ job: @Sendable (any ControlUnit) throws -> T) async throws -> T {
        try await Task.sleep(for: pace)
        guard let session, let current else { throw LinkError.closed }
        defer { units[current.memory.module] = current.memory }
        return try job(session)
    }

    public func close() async {
        session?.close()
        session = nil
        current = nil
    }

    public func identify() -> String { "Voiture de démo" }
    public func voltage() -> Double? { 14.1 }
    public func startOBD() async throws {
        await close()
        try await Task.sleep(for: pace * 4)
    }

    /// The engine answers with real J1979 bytes, from the same memory as its Volkswagen session.
    public func obd(_ request: [UInt8]) async throws -> [[UInt8]] {
        try await Task.sleep(for: pace / 3)
        let sample = Sample.make(running, time: Date().timeIntervalSince(start))
        let faults = (units[.engine] ?? DemoUnit.Memory.factory[.engine]!).faults.filter { $0.standard != nil }
        func pair(_ fault: Fault) -> [UInt8] {
            let digits = Array(fault.standard!.dropFirst()).compactMap(\.hexDigitValue)
            return [UInt8(digits[0] << 4 | digits[1]), UInt8(digits[2] << 4 | digits[3])]
        }
        func list(_ service: UInt8, _ faults: [Fault]) -> [[UInt8]] {
            stride(from: 0, to: max(1, faults.count), by: 3).map { start in
                let bytes = faults.dropFirst(start).prefix(3).flatMap(pair)
                return [service] + bytes + [UInt8](repeating: 0, count: 6 - bytes.count)
            }
        }
        func value(_ number: UInt8) throws -> [UInt8] {
            func byte(_ value: Double) -> UInt8 { UInt8(max(0, min(255, value.rounded()))) }
            func word(_ value: Double) -> [UInt8] { Int(max(0, min(65_535, value))).word }
            switch number {
            case 0: return [0x98, 0x3F, 0x80, 0x10]
            case 1: return [faults.isEmpty ? 0 : 0x80 | UInt8(faults.count), 0x6E, 0x88, 0x08]
            case 0x04: return [byte(sample.load * 2.55)]
            case 0x05: return [byte(sample.coolant + 40)]
            case 0x0B: return [byte(sample.pressure)]
            case 0x0C: return word(sample.rpm * 4)
            case 0x0D: return [byte(sample.speed)]
            case 0x0F: return [byte(sample.intake + 40)]
            case 0x10: return word(sample.flow * 100)
            case 0x11: return [byte(sample.load * 2.55)]
            default: throw LinkError.timeout
            }
        }
        switch request {
        case [3]: return list(0x43, faults.filter { !$0.sporadic })
        case [7]: return list(0x47, faults.filter(\.sporadic))
        case [4]:
            units[.engine, default: DemoUnit.Memory.factory[.engine]!].faults.removeAll(where: \.sporadic)
            return [[0x44]]
        case [2, 2, 0]: return [[0x42, 2, 0] + (faults.first.map(pair) ?? [0, 0])]
        case _ where request.count == 3 && request[0] == 2:
            let frozen: [UInt8: [UInt8]] = [4: [250], 5: [129], 0x0B: [232], 0x0C: Int(3_120 * 4).word, 0x0D: [96], 0x0F: [84], 0x10: Int(10_400).word]
            guard let data = frozen[request[1]] else { throw LinkError.timeout }
            return [[0x42, request[1], 0] + data]
        case _ where request.count == 2 && request[0] == 1: return [[0x41, request[1]] + (try value(request[1]))]
        default: throw LinkError.timeout
        }
    }

    public func read(_ module: Module) async throws -> Reading {
        let info = try await open(module)
        let reading = try await run { unit in Reading(module, info.transport, unit, faults: try unit.faults()) }
        await close()
        return reading
    }
}

/// Control unit side of a KW1281 session.
final class DemoUnit: BlockLink {
    struct Memory: Sendable {
        let module: Module
        let identity: [String]
        var coding: Int
        var workshop = 12_345
        var faults: [Fault]
        var channels: [Int: Int] = [:]
        var outputs: [Int] = []

        static let factory: [Module: Memory] = [
            .engine: .init(
                module: .engine, identity: ["DEMO 906 019", "1,9l TDI demo"], coding: 2,
                faults: [Fault(17_965, 0xA3)], channels: [1: 32_768, 2: 32_768], outputs: [0x0101, 0x0102, 0x0103]),
            .abs: .init(
                module: .abs, identity: ["DEMO 907 379", "ABS demo"], coding: 1_025, faults: [Fault(290, 0x1E)]),
            .cluster: .init(
                module: .cluster, identity: ["DEMO 920 826", "Combine demo"], coding: 2_142, faults: [],
                channels: [2: 180, 3: 100, 4: 3], outputs: [0x0297, 0x0296, 0x0295, 0x0298, 0x031E, 0x029A]),
            .gateway: .init(module: .gateway, identity: ["DEMO 909 901", "Gateway demo"], coding: 6, faults: []),
            .comfort: .init(
                module: .comfort, identity: ["DEMO 959 799", "Confort demo"], coding: 4_097, faults: [Fault(928, 0x9B)],
                channels: [3: 0, 4: 0, 5: 1, 6: 0, 7: 0, 8: 0, 9: 1], outputs: [1458, 1223, 1131, 946]),
            .radio: .init(module: .radio, identity: ["DEMO 035 186", "Radio demo"], coding: 1_401, faults: []),
        ]
    }

    private(set) var memory: Memory
    var scenario = Scenario.idle
    private var replies: [(UInt8, [UInt8])]
    private var queued = [(UInt8, [UInt8])]()
    private var count: UInt8 = 0
    private var tested = 0
    private let start = Date()

    init(_ memory: Memory) {
        self.memory = memory
        replies = []
        replies = present()
        queued = [replies.removeFirst()]
    }

    /// Identity blocks, each one waiting for its acknowledgement.
    private func present() -> [(UInt8, [UInt8])] {
        memory.identity.map { (BlockTitle.text, Array($0.utf8)) }
            + [(BlockTitle.text, [0] + (memory.coding << 1 | memory.workshop >> 16 & 1).word + (memory.workshop & 65_535).word)]
    }

    func receive() throws -> Block {
        guard !queued.isEmpty else { throw LinkError.timeout }
        let next = queued.removeFirst()
        count &+= 1
        return Block(count, next.0, next.1)
    }

    func send(_ block: Block) throws {
        guard block.count == count &+ 1, BlockTitle.requests[block.title] == block.data.count else { throw LinkError.sequence }
        count = block.count
        guard block.title != BlockTitle.end else { return }
        if block.title == BlockTitle.acknowledge {
            queued = [replies.isEmpty ? (BlockTitle.acknowledge, []) : replies.removeFirst()]
        } else {
            replies = answer(block.title, block.data)
            queued = [replies.removeFirst()]
        }
    }

    private func answer(_ title: UInt8, _ data: [UInt8]) -> [(UInt8, [UInt8])] {
        let refusal: [(UInt8, [UInt8])] = [(BlockTitle.refuse, [])]
        switch title {
        case BlockTitle.identity: return present()
        case BlockTitle.readFaults: return faults()
        case BlockTitle.clearFaults:
            // A passing fault goes away, a present one is detected again at once.
            memory.faults.removeAll(where: \.sporadic)
            return faults()
        case BlockTitle.readGroup:
            guard let fields = group(data[0]) else { return refusal }
            return [(BlockTitle.group, fields)]
        case BlockTitle.basicSetting:
            guard memory.module == .engine, let fields = group(data[0], setting: true) else { return refusal }
            return [(BlockTitle.group, fields)]
        case BlockTitle.groupZero: return memory.module == .engine ? [(BlockTitle.values, [118, 0, 87, 102, 128, 14, 0, 131, 76, 52])] : refusal
        case BlockTitle.actuator:
            guard tested < memory.outputs.count else { tested = 0; return refusal }
            tested += 1
            return [(BlockTitle.actuatorName, memory.outputs[tested - 1].word)]
        case BlockTitle.readAdaptation:
            guard let value = memory.channels[Int(data[0])] else { return refusal }
            return [(BlockTitle.adaptation, [data[0]] + value.word)]
        case BlockTitle.testAdaptation, BlockTitle.saveAdaptation:
            guard memory.channels[Int(data[0])] != nil else { return refusal }
            if title == BlockTitle.saveAdaptation { memory.channels[Int(data[0])] = Int(data[1]) << 8 | Int(data[2]) }
            return [(BlockTitle.adaptation, Array(data.prefix(3)))]
        case BlockTitle.coding:
            memory.coding = (Int(data[0]) << 8 | Int(data[1])) >> 1
            return present()
        case BlockTitle.login: return [(BlockTitle.acknowledge, [])]
        default: return refusal
        }
    }

    private func faults() -> [(UInt8, [UInt8])] {
        guard !memory.faults.isEmpty else { return [(BlockTitle.faults, [255, 255, 0x88])] }
        return [(BlockTitle.faults, memory.faults.flatMap { $0.code.word + [$0.status] })]
    }

    private func group(_ number: UInt8, setting: Bool = false) -> [UInt8]? {
        let time = Date().timeIntervalSince(start)
        let sample = Sample.make(scenario, time: time)
        /// Splits a value into the two operands of a product formula.
        func field(_ kind: UInt8, _ value: Double, _ factor: Double) -> [UInt8] {
            let a = max(1, min(255, (value / (factor * 255)).rounded(.up)))
            return [kind, UInt8(a), UInt8(max(0, min(255, (value / (factor * a)).rounded())))]
        }
        func celsius(_ value: Double) -> [UInt8] { [5, 10, UInt8(max(0, min(255, value + 100)))] }
        func offset(_ value: Double) -> [UInt8] { [51, 10, UInt8(max(0, min(255, 128 + value * 25.5)))] }
        let rpm = field(1, sample.rpm, 0.2)
        let boost = sample.pressure * 10
        let asked = boost + (scenario == .road ? 45 * sin(time / 3) - 30 : 0)
        // A basic setting opens and closes the valve every ten seconds.
        let open = Int(time / 5) % 2 == 0
        if setting {
            switch number {
            case 3: return rpm + field(49, 330, 0.04) + field(49, open ? 210 : 420, 0.04) + field(2, open ? 95 : 4, 0.002)
            case 4: return rpm + field(4, 2.1, 0.01) + field(4, 2.0, 0.01) + field(2, 48, 0.002)
            case 11: return rpm + field(18, 1_000, 0.04) + field(18, open ? 1_090 : 1_010, 0.04) + field(2, open ? 85 : 15, 0.002)
            default: return nil
            }
        }
        switch (memory.module, number) {
        case (.engine, 1): return rpm + field(49, 4.6 + (sample.rpm - 900) / 150, 0.04) + field(3, 5.8, 0.002) + celsius(sample.coolant)
        case (.engine, 3): return rpm + field(49, 252 + max(0, sample.pressure - 101) * 5, 0.04) + field(49, 246 + max(0, sample.pressure - 101) * 4.8, 0.04) + field(2, 42, 0.002)
        case (.engine, 7): return celsius(38) + [37, 32, 32] + celsius(sample.intake) + celsius(sample.coolant)
        case (.engine, 8): return rpm + field(49, 47, 0.04) + field(49, 42 - sample.rpm / 2_000, 0.04) + field(49, 44 + sample.pressure / 100, 0.04)
        case (.engine, 11): return rpm + field(18, max(900, asked), 0.04) + field(18, boost, 0.04) + field(2, 58, 0.002)
        case (.engine, 13): return offset(0.21 + 0.05 * sin(time)) + offset(-0.34) + offset(0.62 + 0.08 * sin(time / 2)) + offset(-0.48)
        case (.abs, 1):
            let speed = sample.speed
            return [speed, speed, 0, speed].flatMap { field(7, $0, 0.01) }
        case (.cluster, 1): return field(7, sample.speed, 0.01) + rpm + [16, 0, 1] + [44, 12, 30]
        case (.cluster, 2): return [36, 78, 90] + field(19, 31, 0.01) + field(12, 120, 0.001) + celsius(14)
        case (.comfort, 1): return [16, 0, 0, 16, 0, 0, 16, 0, 1, 16, 0, 0]
        default: return nil
        }
    }
}
