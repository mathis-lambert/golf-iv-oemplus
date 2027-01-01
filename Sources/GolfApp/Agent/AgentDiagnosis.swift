import Agent
import Foundation
import GolfCore

/// Connectors, control units, readings and trips.
extension AgentDesk {
    func diagnosis(_ name: String, _ a: Arguments) async throws -> JSON {
        switch name {
        case "connector list": return .array(w.links.known.map(line))
        case "connector use":
            let id = a.text("id")!
            try navigable()
            switch id {
            case "demo": w.use(.demo)
            case "none": w.use(.none)
            default:
                guard let known = w.links.known.first(where: { $0.id == id || $0.name == id }) else {
                    throw Refusal(.missing, "Connecteur « \(id) » inconnu.", hint: "golfiv connector list. Un nouveau connecteur se choisit dans l’app.")
                }
                guard known.kind != .kkl && known.kind != .serial || w.ports.contains(known.address) else { throw Refusal(.car, "Ce câble n’est pas branché.") }
                w.use(.connector(known))
            }
            return connector
        case "connector test":
            try sourced()
            try free()
            await w.tryLink()
            if case .failed(let reason) = w.linkState { throw Refusal(.car, reason) }
            return connector

        case "scan":
            try sourced(.units)
            try navigable()
            w.path = [.diagnostic, .scan]
            w.startScan(all: a.on("all") ?? false)
            try await wait({ w.scanning }, orElse: w.stopScan)
            guard let report = w.report else { throw Refusal(.car, w.error == nil ? "Aucun calculateur n’a répondu." : reason(), hint: "Contact mis, câble bien enfoncé, puis réessaie.") }
            return outcome(report)
        case "checkup":
            try await check()
            guard let report = w.stranger?.report ?? w.reports.first(where: { $0.check == w.checkup }) else { throw Refusal(.failed, reason()) }
            return outcome(report)
        case "checkup clear":
            try await check()
            guard w.checkup?.faults.isEmpty == false else { throw Refusal(.failed, "Aucun défaut à effacer.") }
            let count = w.checkup!.faults.count
            try await approve("Effacer les défauts du moteur ?", "Un agent demande d’effacer \(plural(count, "défaut")). Un rapport est gardé avant. Les tests antipollution repartent de zéro. Contact mis, moteur arrêté.")
            try navigable()
            w.error = nil
            await w.clearCheckup()
            guard w.error == nil, let check = w.checkup else { throw Refusal(.car, reason()) }
            return ["left": .array(check.faults.map { line($0) })]

        case "report list":
            return .array(w.reports.prefix(max(1, a.whole("limit") ?? 20)).map { ["id": .string(short($0.id)), "date": .string($0.date.ISO8601Format()), "kind": $0.check == nil ? "scan" : "checkup", "units": .whole($0.readings.count), "faults": .whole($0.faults.count), "demo": $0.mode == .simulation ? true : .null] })
        case "report show": return line(try find(a.text("id"), in: w.reports, "Rapport", "report list"))
        case "code":
            let fault = Fault(try code(a.text("code")), 0)
            let entry = fault.entry
            return line(fault) + [
                "meaning": .text(entry?.meaning ?? "Aucune explication connue. Le code reste celui donné par le calculateur."), "signs": .some((entry?.signs ?? []).map(JSON.string)), "causes": .some((entry?.causes ?? []).map(JSON.string)),
                "checks": .some((entry?.checks ?? []).map(JSON.string)), "zone": .text(entry?.zone.rawValue), "unsure": entry?.single == true ? true : .null,
            ]
        case "state":
            return ["issues": .array(w.state.items.map { item in
                let from: JSON = switch item.source {
                case .repair(let id): ["repair": .string(short(id))]
                case .fault(let module, let fault, let report): ["unit": .string(word(module)), "code": .string(fault.label), "report": .string(short(report))]
                }
                return ["title": .string(item.title), "urgency": .string(urgency(item.urgency)), "zone": .string(item.zone.rawValue), "since": .string(Arguments.day(item.date))] + from
            }), "readUnits": .array(w.state.readings.sorted { $0.key.rawValue < $1.key.rawValue }.map { ["unit": .string(word($0.key)), "date": .string(Arguments.day($0.value))] })]
        case "health":
            return .array(w.trends(await w.recentTrips()).map { trend in
                ["title": .string(trend.title), "unit": .text(trend.unit), "last": .measure(trend.points.last?.value), "date": .text(trend.points.last.map { Arguments.day($0.date) }), "usualLow": .measure(trend.low), "usualHigh": .measure(trend.high),
                 "ok": trend.points.last.flatMap { trend.fits($0.value) }.map(JSON.bool) ?? .null, "drift": .measure(trend.drift), "readings": .whole(trend.points.count), "advice": .string(trend.advice)]
            })

        case "unit list":
            return .array(Module.usb.map { module in
                ["unit": .string(word(module)), "address": .string(module.id), "title": .string(module.title), "lastRead": .text(w.state.readings[module].map(Arguments.day)), "recognised": w.vehicle.verified[module.id] != nil ? true : .null, "knownOutputs": w.knownOutputs(of: module).isEmpty ? .null : .whole(w.knownOutputs(of: module).count)]
            })
        case "unit show":
            let unit = try await enter(try module(a.text("unit")))
            return ["unit": .string(word(unit.module)), "title": .string(unit.module.title), "identity": .string(unit.identity), "coding": .whole(unit.coding), "transport": .string(unit.transport), "functions": .array(unit.capabilities.map(\.rawValue).sorted().map(JSON.string)), "recognised": .bool(w.canWrite)]
        case "unit faults":
            let module = try module(a.text("unit"))
            _ = try await enter(module, .faults(module))
            return ["unit": .string(word(module)), "faults": .array(try await memory().map { line($0) })]
        case "unit clear":
            let module = try module(a.text("unit"))
            _ = try await enter(module, .faults(module))
            try recognised()
            let count = try await memory().count
            guard count > 0 else { throw Refusal(.failed, "Aucun défaut à effacer.") }
            try await approve("Effacer les défauts : \(module.title) ?", "Un agent demande d’effacer \(plural(count, "défaut")). Un rapport est gardé avant. Contact mis, moteur arrêté.")
            _ = try await enter(module, .faults(module))
            w.error = nil
            await w.clearFaults()
            guard w.error == nil, w.unit != nil else { throw Refusal(.car, w.unitError ?? reason()) }
            return ["unit": .string(word(module)), "left": .array(w.memory.map { line($0) })]
        case "unit measure": return try await measure(try module(a.text("unit")), a)

        case "output list":
            let module = try module(a.text("unit"))
            let known = w.knownOutputs(of: module)
            return ["unit": .string(word(module)), "outputs": .array(known.map { ["code": .whole($0), "title": .string(w.name(of: $0, in: module))] }), "note": known.isEmpty ? "Aucune sortie connue. « output run » sans numéro les découvre une par une." : .null]
        case "output run":
            let module = try module(a.text("unit")), code = a.whole("code")
            let unit = try await enter(module, .outputs(module))
            guard unit.capabilities.contains(.actuators) else { throw Refusal(.failed, "Ce calculateur n’a pas de test des sorties.") }
            try recognised()
            let target = code.map { w.name(of: $0, in: module) } ?? "la sortie suivante"
            try await approve("Actionner : \(target) ?", "Un agent demande ce test sur le calculateur \(module.title). Les sorties d’avant marchent aussi, l’une après l’autre. Moteur arrêté, contact mis, frein à main serré, une clé sur toi, les mains loin des vitres, des courroies et des ventilateurs.")
            _ = try await enter(module, .outputs(module))
            do {
                if let code {
                    guard try await w.reachOutput(code) else { throw Refusal(.missing, "Le calculateur n’a pas proposé cette sortie.", hint: "golfiv output list " + word(module)) }
                } else if try await w.stepOutput() == nil {
                    guard w.test?.refused != true else { throw Refusal(.car, "Le calculateur refuse le test dans cet état.", hint: "Contact mis, moteur arrêté.") }
                    return ["unit": .string(word(module)), "finished": true]
                }
            } catch {
                // On its own: the caller may be gone, the output must stop all the same.
                await Task { await w.stopOutputs() }.value
                throw error
            }
            let now = w.test?.ran.last
            return ["unit": .string(word(module)), "code": .whole(now), "title": .text(now.map { w.name(of: $0, in: module) }), "note": "S’arrête avec « golfiv output stop », ou seule après une minute."]
        case "output stop":
            let running = w.test != nil
            await w.stopOutputs()
            return ["stopped": .bool(running)]

        case "trip list":
            return .array(w.drive.headers.sorted { $0.start > $1.start }.prefix(max(1, a.whole("limit") ?? 20)).map { ["id": .string(short($0.id)), "start": .string($0.start.ISO8601Format()), "demo": $0.simulation != nil ? true : .null] })
        case "trip show":
            let header = try find(a.text("id"), in: w.drive.headers, "Trajet", "trip list"), file = DriveArchive(directory: Archive.directory.appending(path: "roulages")).url(header.id)
            let run = try await Task.detached { try DriveArchive.read(file: file) }.value, sum = TripSummary(run.samples)
            return ["id": .string(short(header.id)), "start": .string(header.start.ISO8601Format()), "seconds": .whole(run.samples.last?.second), "km": .measure(sum.kilometres), "meanSpeed": .measure(sum.mean), "topSpeed": .measure(sum.topSpeed), "boostBar": .measure(sum.boost), "warmupSeconds": .whole(sum.warmup),
                    "extremes": .array(DriveSignal.allCases.compactMap { signal in sum.extremes[signal].map { ["signal": .string(signal.rawValue), "low": .measure($0.lowerBound), "high": .measure($0.upperBound), "unit": .string(signal.unit)] } }),
                    "marks": .some(run.marks.sorted { $0.key < $1.key }.map { ["second": .whole($0.key), "text": .string($0.value)] })]
        default: throw Refusal(.usage, "« \(name) » n’est pas branchée.")
        }
    }

    // MARK: Words

    func word(_ module: Module) -> String { "\(module)" }
    /// Airbags are not in the list, whatever is asked.
    func module(_ text: String?) throws -> Module {
        let text = (text ?? "").lowercased()
        guard let module = Module.usb.first(where: { word($0) == text || $0.id.lowercased() == text || $0.title.lowercased() == text }) else {
            throw Refusal(.missing, text == "airbags" || text == "15" ? "L’app n’interroge jamais les airbags." : "Calculateur « \(text) » inconnu. Connus : " + Module.usb.map(word).joined(separator: ", ") + ".")
        }
        return module
    }
    func code(_ text: String?) throws -> Int {
        let text = (text ?? "").lowercased()
        guard let code = Find.code(String(repeating: "0", count: Int(text) == nil ? 0 : max(0, 5 - text.count)) + text) else { throw Refusal(.usage, "« \(text) » n’est pas un code. Exemples : 17965, 00928, P0101.") }
        return code
    }

    // MARK: Talking to the car

    private func sourced(_ feature: Feature? = nil) throws {
        guard w.source != .none else { throw Refusal(.car, "Aucun connecteur choisi.", hint: "golfiv connector list, ou golfiv connector use demo pour la voiture de démo.") }
        if let feature, !w.can(feature) { throw Refusal(.car, LinkError.limited.rawValue) }
    }
    /// Nothing here lasts more than a few minutes, and a caller that leaves stops what it started.
    private func wait(_ going: () -> Bool, orElse stop: () -> Void = {}) async throws {
        while going() {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { stop(); throw error }
        }
    }
    /// Opens the control unit on its page, so that the owner sees what is being read.
    private func enter(_ module: Module, _ page: Place? = nil) async throws -> UnitInfo {
        try sourced(.units)
        try navigable()
        if w.place != page, page != nil || w.unit?.module != module { w.path = [.diagnostic, .units, .unit(module)] + (page.map { [$0] } ?? []) }
        if w.unitError != nil { w.reconnect() }
        try await wait { w.unit?.module != module && w.unitError == nil && w.opening != nil }
        guard let unit = w.unit, unit.module == module else { throw Refusal(.car, w.unitError ?? "Le calculateur n’a pas répondu.") }
        return unit
    }
    private func recognised() throws {
        guard w.canWrite else { throw Refusal(.refused, "Le propriétaire n’a pas encore confirmé que ce calculateur est bien celui de sa voiture.", hint: "Demande-lui d’ouvrir cette page dans l’app et de comparer l’identité lue.") }
    }
    private func memory() async throws -> [Fault] {
        w.error = nil
        await w.readFaults()
        guard w.memoryRead, w.error == nil else { throw Refusal(.car, w.unitError ?? reason()) }
        return w.memory
    }
    private func check() async throws {
        try sourced()
        try navigable()
        w.path = [.diagnostic, .checkup]
        w.startCheckup()
        try await wait { w.checking }
        guard w.checkError == nil, w.checkup != nil else { throw Refusal(.car, w.checkError ?? "Le moteur n’a pas répondu.") }
    }
    private func measure(_ module: Module, _ a: Arguments) async throws -> JSON {
        let groups = a.list("group").compactMap(UInt8.init), count = a.whole("samples") ?? 1
        guard groups.count == a.list("group").count, !groups.contains(0), groups.count <= 12 else { throw Refusal(.usage, "« group » attend 1 à 12 numéros entre 1 et 255.") }
        guard (1...60).contains(count) else { throw Refusal(.usage, "« samples » va de 1 à 60.") }
        _ = try await enter(module)
        let labels = w.labels(for: module), start = Date.now
        var samples = [JSON](), refused = Set<UInt8>()
        for _ in 0..<count {
            var list = [JSON]()
            for group in groups where !refused.contains(group) {
                do {
                    let fields = try await w.ask { try $0.group(group) }, known = labels?.groups.first { $0.number == Int(group) }
                    list.append(["group": .whole(Int(group)), "title": .text(known?.title), "fields": .array(fields.enumerated().map { index, field in
                        ["title": .text(known.flatMap { $0.fields.indices.contains(index) ? $0.fields[index].title : nil }), "value": field.number.map { .measure($0) } ?? .string(field.text), "unit": .text(field.unit)]
                    })])
                } catch LinkError.refused { refused.insert(group) }
            }
            samples.append(["second": .measure((Date.now.timeIntervalSince(start) * 10).rounded() / 10), "groups": .array(list)])
        }
        return ["unit": .string(word(module)), "samples": .array(samples), "refused": .some(refused.sorted().map { .whole(Int($0)) })]
    }

    // MARK: Telling

    var connector: JSON {
        var name: String?, volts: Double?, state = "idle"
        switch w.linkState {
        case .idle: break
        case .checking: state = "checking"
        case .ready(let known, let read): state = "ready"; name = known; volts = read
        case .failed(let reason): state = "failed"; name = reason
        }
        return ["source": .string(w.demo ? "demo" : w.connector == nil ? "none" : w.connector!.id), "kind": .text(w.connector?.kind.rawValue), "state": w.source == .none ? .null : .string(state), "detail": .text(name), "volts": .measure(volts), "readsUnits": .bool(w.source != .none && w.can(.units))]
    }
    private func line(_ item: Connector) -> JSON {
        ["id": .string(item.id), "name": .string(item.name), "kind": .string(item.kind.rawValue), "readsUnits": .bool(item.kind == .kkl), "inUse": w.connector == item ? true : .null, "plugged": item.kind == .kkl || item.kind == .serial ? .bool(w.ports.contains(item.address)) : .null]
    }
    private func line(_ fault: Fault) -> JSON {
        ["code": .string(fault.label), "standard": .text(fault.standard), "title": .string(fault.title), "symptom": .text(fault.symptom), "sporadic": fault.sporadic ? true : .null, "urgency": .string(urgency(fault.urgency))]
    }
    /// A reading that looks like another car waits for the owner before it is kept.
    private func outcome(_ report: Report) -> JSON {
        line(report) + ["warning": .text(w.stranger.map { $0.reason + " L’app demande au propriétaire si elle doit garder cette lecture." })]
    }
    private func line(_ report: Report) -> JSON {
        ["id": .string(short(report.id)), "date": .string(report.date.ISO8601Format()), "demo": report.mode == .simulation ? true : .null, "summary": .string(report.summary),
         "readings": .array(report.readings.map { ["address": .string($0.address), "title": .string($0.name), "identity": .text($0.identity), "coding": .whole($0.coding), "faults": $0.codes.map { .array($0.map { line($0) }) } ?? .null, "unread": $0.codes == nil ? true : .null] }),
         "failures": .some(report.failures.sorted { $0.key < $1.key }.map { ["address": .string($0.key), "reason": .string($0.value)] }),
         "check": report.check.map { check in
            ["lamp": check.status.map { .bool($0.lamp) } ?? .null, "volts": .measure(check.voltage), "tests": .some((check.status?.tests ?? []).map { ["title": .string($0.title), "done": .bool($0.done)] }),
             "values": .some(check.values.sorted { $0.key.rawValue < $1.key.rawValue }.map { ["title": .string($0.key.title), "value": .measure($0.value), "unit": .text($0.key.unit)] }),
             "frozenBy": .text(check.frozenBy?.label), "frozen": .some(check.frozen.sorted { $0.key.rawValue < $1.key.rawValue }.map { ["title": .string($0.key.title), "value": .measure($0.value), "unit": .text($0.key.unit)] })]
         } ?? .null]
    }
}
