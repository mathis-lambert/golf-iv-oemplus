import GolfCore
import SwiftUI

/// What the owner can move on the 3D car without opening a page.
enum Control: String, CaseIterable, Identifiable {
    case lock, hazard, beam, wipers, doors, brakes, dome, parade
    var id: String { rawValue }

    @MainActor func title(_ stage: StageModel) -> String {
        switch self {
        case .lock: stage.twin.locked ? "Déverrouiller" : "Verrouiller"
        case .hazard: "Détresse"
        case .beam: "Phares"
        case .wipers: "Essuie-glaces"
        case .doors: stage.open ? "Fermer" : "Portes"
        case .brakes: "Frein"
        case .dome: "Plafonnier"
        case .parade: "Tous les feux"
        }
    }
    @MainActor func symbol(_ stage: StageModel) -> String {
        switch self {
        case .lock: stage.twin.locked ? "lock.fill" : "lock.open.fill"
        case .hazard: "exclamationmark.triangle"
        case .beam: "headlight.low.beam"
        case .wipers: "windshield.front.and.wiper"
        case .doors: "car.top.door.front.left.and.front.right.open"
        case .brakes: "brakesignal"
        case .dome: "lightbulb"
        case .parade: "sparkles"
        }
    }
    @MainActor func on(_ stage: StageModel) -> Bool {
        let twin = stage.twin
        return switch self {
        case .lock: twin.locked
        case .hazard: twin.signal == .hazard
        case .beam: twin.beam == .low || twin.beam == .high
        case .wipers: twin.sweep != .off
        case .doors: stage.open
        case .brakes: twin.brakes
        case .dome: twin.cabin
        case .parade: stage.parading
        }
    }
    /// The first ones fit on the home page.
    static let home: [Control] = [.lock, .hazard, .beam, .wipers, .doors, .parade]
}

extension StageModel {
    var open: Bool { Door.allCases.contains { twin[$0] > 0 } }

    func set(_ control: Control, _ on: Bool) {
        switch control {
        case .lock: lock(on)
        case .hazard: twin.signal = on ? .hazard : .off
        case .beam: twin.beam = on ? .low : .off
        case .wipers: twin.sweep = on ? .normal : .off
        case .doors:
            if on, twin.locked { lock(false) }
            for door in Door.allCases { twin[door] = on ? door.limit : 0 }
        case .brakes: twin.brakes = on
        case .dome: twin.cabin = on
        case .parade: parade(on)
        }
    }
    func toggle(_ control: Control) { set(control, !control.on(self)) }

    /// Doors shut, pins down, and the indicators answer like on the car: once to lock, twice to unlock.
    func lock(_ closed: Bool) {
        let moving = open
        if closed { for door in Door.allCases { twin[door] = 0 } }
        play {
            if closed, moving { await $0.pause(0.45) }
            $0.twin.locked = closed
            if $0.twin.signal == .hazard { $0.twin.signal = .off }
            for _ in 0..<(closed ? 1 : 2) {
                $0.twin.confirmation = true
                await $0.pause(0.34)
                $0.twin.confirmation = false
                await $0.pause(0.22)
            }
        }
    }
    /// Every lamp in turn, front then back, to look at them one by one.
    private func parade(_ on: Bool) {
        guard on else { play { _ in }; return }
        play {
            $0.parading = true
            let steps: [Set<Lamp.Function>] = [[.position, .tail], [.dipped], [.main], [.fog, .rearFog], [.frontIndicator, .repeater, .rearIndicator], [.brake], [.reverse]]
            for step in steps {
                for lamp in Lamp.allCases { $0.twin.set(lamp, lit: step.contains(lamp.function)) }
                await $0.pause(0.75)
            }
        }
    }
    /// One little scene at a time. The next one, or a page change, cuts it short and leaves no lamp behind.
    private func play(_ scene: @escaping @MainActor (StageModel) async -> Void) {
        let earlier = playing
        earlier?.cancel()
        playing = Task { [weak self] in
            await earlier?.value
            guard let self, !Task.isCancelled else { return }
            await scene(self)
            self.parading = false
            self.twin.confirmation = false
            for lamp in Lamp.allCases { self.twin.set(lamp, lit: nil) }
        }
    }
    func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
}

/// Outputs of a control unit being tried one after the other.
struct OutputTest: Equatable {
    let module: Module
    var ran = [Int]()
    var finished = false
    var refused = false
    /// Output the test runs to by itself.
    var goal: Int?
}

/// Outputs one control unit has shown, in its own order.
struct KnownOutputs: Codable, Equatable { var identity: String; var codes: [Int] }

extension Workshop {
    private static let names: [Int: String] = [
        0x0297: "Aiguille de vitesse", 0x0296: "Aiguille de régime", 0x0295: "Jauge de température", 0x0298: "Jauge de carburant",
        0x031E: "Segments de l’écran", 0x029A: "Gong", 0x0272: "Témoin de préchauffage", 0x02F2: "Témoin de température",
        0x02F3: "Témoin de pression d’huile", 0x0416: "Témoin de plaquettes", 0x043B: "Témoin de lave-glace", 0x0299: "Témoin de ceinture",
    ]
    /// An output carries the number of the part it moves, the one used by the fault codes.
    func name(of output: Int, in module: Module) -> String {
        outputs(of: module)[output] ?? Self.names[output] ?? FaultEntry.catalog[output]?.title ?? String(format: "Sortie %05d", output)
    }
    func knownOutputs(of module: Module) -> [Int] { (demo ? practice[module.id] : vehicle.outputs?[module.id])?.codes ?? [] }

    /// Starts the next output. Nil once the control unit has run them all.
    @discardableResult func stepOutput() async throws -> Int? {
        guard canWrite, let unit, !busy else { throw LinkError.closed }
        let module = unit.module
        var next = test?.module == module && test?.finished == false && test?.refused == false ? test! : OutputTest(module: module)
        next.goal = test?.goal
        test = next
        let code = try await ask { try $0.actuate() }
        // Stopped while the answer was on its way.
        guard test == next else { throw Elsewhere() }
        next.refused = code == nil && next.ran.isEmpty
        if let code { next.ran.append(code) } else if !next.refused { next.finished = true }
        withAnimation(Theme.motion) { test = next }
        learn(next.ran, unit)
        if demo { show(output: code) }
        // An output is not left running while nobody looks.
        watchdog?.cancel()
        if code != nil {
            watchdog = Task { [weak self] in
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { return }
                // On its own, because stopping cancels this one.
                await Task { await self?.stopOutputs() }.value
            }
        }
        return code
    }
    /// Runs the outputs in order up to the one wanted. The control unit knows no other way.
    func reachOutput(_ code: Int) async throws -> Bool {
        if test != nil { await stopOutputs() }
        // The session opens again when the control unit cannot stop a test.
        while unit == nil, unitError == nil, opening != nil { try await Task.sleep(for: .milliseconds(100)) }
        guard let unit else { throw LinkError.closed }
        test = OutputTest(module: unit.module, goal: code)
        defer { test?.goal = nil }
        for _ in 0..<60 {
            guard test?.goal == code, let now = try await stepOutput() else { return false }
            if now == code { return true }
            try await Task.sleep(for: .seconds(demo ? 0.5 : 1.2))
        }
        return false
    }
    func stopOutputs() async {
        watchdog?.cancel()
        guard test != nil else { return }
        let running = test?.finished == false && test?.ran.isEmpty == false
        withAnimation(Theme.motion) { test = nil }
        if running { await stopTest() }
        if demo { show(output: nil) }
    }
    private func learn(_ codes: [Int], _ unit: UnitInfo) {
        let before = knownOutputs(of: unit.module)
        let known = (demo ? practice[unit.module.id] : vehicle.outputs?[unit.module.id])?.identity == unit.identity
        guard !known || codes.count > before.count else { return }
        let value = KnownOutputs(identity: unit.identity, codes: codes)
        if demo { practice[unit.module.id] = value } else { vehicle.outputs = (vehicle.outputs ?? [:]).merging([unit.module.id: value]) { $1 } }
    }
    /// The practice car answers in 3D.
    private func show(output code: Int?) {
        switch code {
        case 0x0297: stage.needles = Sample(rpm: 0, speed: 130, coolant: 50)
        case 0x0296: stage.needles = Sample(rpm: 3000, speed: 0, coolant: 50)
        case 0x0295: stage.needles = Sample(rpm: 0, speed: 0, coolant: 90)
        case 1_458: stage.lock(true)
        case 1_223: stage.lock(false)
        case 1_131: stage.twin.signal = .hazard
        case 946: stage.twin.signal = .off; stage.twin.cabin = true
        case nil:
            stage.needles = nil
            stage.twin.signal = .off
            stage.twin.cabin = false
        default: stage.needles = Sample(rpm: 0, speed: 0, coolant: 50)
        }
    }
}
