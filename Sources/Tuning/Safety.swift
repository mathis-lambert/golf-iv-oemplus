import Foundation

public struct SafetyFinding: Identifiable, Hashable, Sendable {
    public enum Severity: Int, Comparable, Sendable {
        case warning, block
        public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
        public var title: String { self == .block ? "Bloquant" : "À vérifier" }
    }
    public enum Rule: String, CaseIterable, Sendable {
        case integrity, unverifiable, plausible, smoke, torque, boost, cutoff, duration, injectionEnd
        case injectionStart, duty, slope, demand, injectorRange, divergence
        case pedal, overspeed, altitude, durationShape, turboShape, recognition
        public var title: String {
            switch self {
            case .integrity: "Zone interdite"
            case .unverifiable: "Contrôle impossible"
            case .plausible: "Valeur impossible"
            case .smoke: "Fumée"
            case .torque: "Couple estimé"
            case .boost: "Pression de turbo"
            case .cutoff: "Marge avant la coupure"
            case .duration: "Durée d’injection"
            case .injectionEnd: "Fin d’injection"
            case .injectionStart: "Début d’injection"
            case .duty: "Commande du turbo"
            case .slope: "Marche trop raide"
            case .demand: "Demande et limiteur"
            case .injectorRange: "Au-delà des durées connues"
            case .divergence: "Blocs différents"
            case .pedal: "Réponse à la pédale"
            case .overspeed: "Protection du surrégime"
            case .altitude: "Réduction en altitude"
            case .durationShape: "Forme des durées"
            case .turboShape: "Protection du turbo"
            case .recognition: "Carte à confirmer"
            }
        }
    }

    public let rule: Rule
    public let severity: Severity
    public let block: Int?
    /// Address of the map, see `Calibration.map(at:)`.
    public let map: Int?
    public let mapTitle: String
    /// Worst cell first.
    public let cells: [MapCell]
    public let value: Double?
    public let limit: Double?
    public let unit: String
    public let message: String

    public var cell: MapCell? { cells.first }
    public var id: String { "\(rule.rawValue).\(severity.rawValue).\(block ?? 0).\(map ?? -1)" }
}

public struct SafetyReport: Hashable, Sendable {
    /// Blocking findings first.
    public let findings: [SafetyFinding]
    public var blocks: [SafetyFinding] { findings.filter { $0.severity == .block } }
    public var warnings: [SafetyFinding] { findings.filter { $0.severity == .warning } }
    public var allowsExport: Bool { blocks.isEmpty }
}

/// Compares a modified firmware with its original. Only what moved away from the original is judged.
public enum Safety {
    public static func check(_ draft: Draft, turbo: Turbocharger = .unknown) -> SafetyReport {
        check(draft.firmware, against: draft.original, turbo: turbo)
    }

    public static func check(
        _ firmware: Firmware, against original: Calibration, turbo: Turbocharger = .unknown
    ) -> SafetyReport {
        var findings = integrity(firmware, original)
        for block in original.blocks where block.isUsed {
            findings += SafetyPass(original, firmware, block.id, turbo).run()
        }
        findings += divergence(firmware, original)
        return SafetyReport(
            findings: findings.sorted {
                ($0.severity.rawValue, $1.block ?? 0, $1.map ?? 0, $1.rule.rawValue)
                    > ($1.severity.rawValue, $0.block ?? 0, $0.map ?? 0, $0.rule.rawValue)
            })
    }

    /// Nothing outside editable cells and checksums may differ.
    private static func integrity(_ firmware: Firmware, _ original: Calibration) -> [SafetyFinding] {
        let slots = Set(original.checksum.best.variant.regions.flatMap { Array($0.upperBound - 4..<$0.upperBound) })
        var foreign: [Int] = []
        var locked: [Int: CalibrationMap] = [:]
        for address in original.firmware.differences(with: firmware).joined() where !slots.contains(address) {
            guard let map = original.map(at: address) else { foreign.append(address); continue }
            if original.lock(of: map) != nil { locked[map.id] = map }
        }
        var findings = locked.values.map { map in
            SafetyFinding(
                rule: .integrity, severity: .block, block: map.block, map: map.id, mapTitle: map.title, cells: [], value: nil,
                limit: nil, unit: "", message: "« \(map.title) » est en lecture seule et a été modifiée. \(original.lock(of: map) ?? "")")
        }
        if let first = foreign.first {
            findings.append(.init(
                rule: .integrity, severity: .block, block: nil, map: nil, mapTitle: "Hors des cartes", cells: [],
                value: Double(foreign.count), limit: 0, unit: "octets",
                message: "\(foreign.count) octets ont changé en dehors des cartes, à partir de \(first.hex). L’export est refusé."))
        }
        return findings
    }

    private static func divergence(_ firmware: Firmware, _ original: Calibration) -> [SafetyFinding] {
        var seen: Set<CalibrationMap.Key> = []
        return original.maps.compactMap { map in
            guard map.lock == nil, seen.insert(map.key).inserted else { return nil }
            let apart = original.twins(of: map).filter {
                $0.relation == .identical && $0.map.raw(in: firmware) != map.raw(in: firmware)
            }
            guard !apart.isEmpty else { return nil }
            let blocks = ([map] + apart.map(\.map)).map { "\($0.block)" }.joined(separator: ", ")
            return SafetyFinding(
                rule: .divergence, severity: .warning, block: map.block, map: map.id, mapTitle: map.title, cells: [],
                value: nil, limit: nil, unit: "",
                message: "Cette carte était la même dans les blocs \(blocks), elle ne l’est plus. Le codage du calculateur choisit le bloc utilisé : vérifie le tien, ou copie les valeurs dans tous les blocs.")
        }
    }
}

/// Checks of one calibration block.
struct SafetyPass {
    typealias Severity = SafetyFinding.Severity
    typealias Rule = SafetyFinding.Rule

    let original: Calibration
    let firmware: Firmware
    let block: Int
    let turbo: Turbocharger
    let maps: [CalibrationMap]
    let changed: [CalibrationMap]
    let before: EngineModel
    let after: EngineModel

    init(_ original: Calibration, _ firmware: Firmware, _ block: Int, _ turbo: Turbocharger) {
        self.original = original
        self.firmware = firmware
        self.block = block
        self.turbo = turbo
        maps = original.maps(in: block)
        changed = maps.filter { $0.raw(in: original.firmware) != $0.raw(in: firmware) }
        before = EngineModel(original, original.firmware, block: block)
        after = EngineModel(original, firmware, block: block)
    }

    func run() -> [SafetyFinding] {
        guard !changed.isEmpty else { return [] }
        return unverifiable() + plausible() + smoke() + torque() + boost() + duration() + injectionEnd() + shifts()
            + slopes() + demand() + injectorRange() + envelope() + recognition()
    }

    // MARK: Helpers

    /// A value that broke a limit. `excess` ranks the cells.
    struct Hit { let cell: MapCell, value, limit, excess: Double, severity: Severity }

    func old(_ map: CalibrationMap, _ cell: MapCell) -> Double {
        map.value(original.firmware, row: cell.row, column: cell.column)
    }
    func new(_ map: CalibrationMap, _ cell: MapCell) -> Double {
        map.value(firmware, row: cell.row, column: cell.column)
    }
    func moved(_ map: CalibrationMap) -> [MapCell] {
        CellRange(all: map).cells.filter { old(map, $0) != new(map, $0) }
    }
    func of(_ kinds: MapKind...) -> [CalibrationMap] { maps.filter { kinds.contains($0.kind) } }
    func touched(_ kinds: MapKind...) -> CalibrationMap? { changed.first { kinds.contains($0.kind) } }

    /// One finding per severity, carrying every cell.
    func report(
        _ rule: Rule, _ map: CalibrationMap, _ hits: [Hit], unit: String, _ message: (Hit, String) -> String
    ) -> [SafetyFinding] {
        [Severity.block, .warning].compactMap { severity in
            let hits = hits.filter { $0.severity == severity }.sorted { $0.excess > $1.excess }
            guard let worst = hits.first else { return nil }
            return SafetyFinding(
                rule: rule, severity: severity, block: block, map: map.id, mapTitle: map.title, cells: hits.map(\.cell),
                value: worst.value, limit: worst.limit, unit: unit, message: message(worst, map.position(of: worst.cell)))
        }
    }
    func number(_ value: Double, _ digits: Int = 0) -> String {
        value.formatted(.number.precision(.fractionLength(digits)).locale(MapScale.french))
    }

    // MARK: Rules

    private func unverifiable() -> [SafetyFinding] {
        func finding(_ map: CalibrationMap, _ missing: String) -> SafetyFinding {
            .init(
                rule: .unverifiable, severity: .block, block: block, map: map.id, mapTitle: map.title, cells: [], value: nil,
                limit: nil, unit: "", message: "Impossible de contrôler cette modification : \(missing) dans le bloc \(block). Sans contrôle, pas d’export.")
        }
        var findings: [SafetyFinding] = []
        if let map = touched(.driverWish, .torqueLimiter, .smokeLimiter, .fuelByAir, .fuelByPressure), !after.canLimitFuel {
            findings.append(finding(map, "la demande, le limiteur de couple ou celui de fumée n’a pas été reconnu"))
        }
        if let map = touched(.boostTarget, .boostLimit, .boostDuty),
            after.target == nil || after.ceiling == nil || of(.boostCutoff).isEmpty
        {
            findings.append(finding(map, "la consigne, la limite ou la coupure de turbo n’a pas été reconnue"))
        }
        let injection = touched(.injectionDuration, .injectionStart)
        if let map = injection ?? touched(.driverWish, .torqueLimiter), !after.canTimeInjection {
            findings.append(finding(map, "les cartes de début et de durée d’injection n’ont pas toutes été reconnues"))
        }
        return findings
    }

    private func plausible() -> [SafetyFinding] {
        changed.filter { $0.lock == nil }.flatMap { map in
            let range = map.kind.plausible
            let hits = moved(map).filter { !map.accepts(firmware.signed(map.address(row: $0.row, column: $0.column))) }.map { cell in
                let value = new(map, cell)
                let limit = value > range.upperBound ? range.upperBound : range.lowerBound
                return Hit(cell: cell, value: value, limit: limit, excess: abs(value - limit), severity: .block)
            }
            return report(.plausible, map, hits, unit: map.scale.unit) { hit, position in
                "À \(position), \(map.scale.text(hit.value)) n’a pas de sens physique."
            }
        }
    }

    private func smoke() -> [SafetyFinding] {
        of(.smokeLimiter, .fuelByAir, .fuelByPressure).flatMap { map -> [SafetyFinding] in
            guard let rows = map.rows?.values, let columns = map.columns?.values else { return [] }
            let factor = map.kind == .fuelByPressure ? TuningLimits.airPerPressure : 1
            let hits = CellRange(all: map).cells.compactMap { cell -> Hit? in
                let fuel = new(map, cell)
                let delivered = fuel * after.delivery(fuel, rows[cell.row])
                guard delivered > old(map, cell) + 0.005, delivered > 0 else { return nil }
                let ratio = columns[cell.column] * factor / delivered
                guard ratio < TuningLimits.smokeWarning else { return nil }
                return Hit(
                    cell: cell, value: ratio, limit: TuningLimits.smokeBlock, excess: -ratio,
                    severity: ratio < TuningLimits.smokeBlock ? .block : .warning)
            }
            return report(.smoke, map, hits, unit: "air/gazole") { hit, position in
                let air = columns[hit.cell.column] * factor
                let advice = "Reste sous \(number(air / TuningLimits.smokeWarning, 1)) mg/cp ici."
                return hit.severity == .block
                    ? "À \(position), il n’y a que \(number(hit.value, 1)) fois plus d’air que de gazole. Sous 17, le moteur fume et l’échappement surchauffe. \(advice)"
                    : "À \(position), le mélange approche de la limite de fumée. \(advice)"
            }
        }
    }

    func speeds() -> [Double] {
        let axes = [after.limiter?.columns, after.demand?.rows].compactMap { $0 }
        let last = axes.compactMap { $0.max() }.min() ?? 0
        return Set(axes.flatMap { $0 } + Array(stride(from: 1_000.0, through: 5_000, by: 100))).filter { (1_000...max(last, 1_000)).contains($0) }.sorted()
    }

    /// Nearest cell of the limiter, to point at something in the table.
    private func anchor(_ map: CalibrationMap, _ speed: Double) -> MapCell {
        let values = map.columns?.values ?? [0]
        let column = values.indices.min { abs(values[$0] - speed) < abs(values[$1] - speed) } ?? 0
        return MapCell(row: map.rowCount - 1, column: column)
    }

    private func torque() -> [SafetyFinding] {
        guard let map = of(.torqueLimiter).first else { return [] }
        let hits = speeds().compactMap { speed -> Hit? in
            guard let fuel = after.fullLoad(speed), let stock = before.fullLoad(speed) else { return nil }
            let value = EngineModel.torque(fuel * after.delivery(fuel, speed), speed)
            guard value > EngineModel.torque(stock, speed) + 0.1, value > TuningLimits.torqueWarning else { return nil }
            let block = value > TuningLimits.torqueBlock
            return Hit(
                cell: anchor(map, speed), value: value, limit: block ? TuningLimits.torqueBlock : TuningLimits.torqueWarning,
                excess: value, severity: block ? .block : .warning)
        }
        return report(.torque, map, hits, unit: "Nm") { hit, _ in
            hit.severity == .block
                ? "Le couple estimé atteint \(number(hit.value)) Nm. Au-delà de 330 Nm, l’embrayage et le volant moteur d’origine ne sont plus à l’abri."
                : "Le couple estimé atteint \(number(hit.value)) Nm. Un embrayage fatigué peut patiner."
        }
    }

    private func boost() -> [SafetyFinding] {
        let cutoff = of(.boostCutoff).first.map { $0.value(original.firmware, row: 0, column: 0) }
        return of(.boostTarget, .boostLimit).flatMap { map -> [SafetyFinding] in
            let highest = map.values(in: original.firmware).joined().max() ?? 0
            let ceiling = turbo.ceiling(original: highest)
            let raised = moved(map).filter { new(map, $0) > old(map, $0) }
            let over = raised.compactMap { cell -> Hit? in
                let value = new(map, cell)
                return value > ceiling ? Hit(cell: cell, value: value, limit: ceiling, excess: value, severity: .block) : nil
            }
            var findings = report(.boost, map, over, unit: "mbar") { hit, position in
                "À \(position), \(number(hit.value)) mbar dépassent le plafond de \(number(hit.limit)) mbar pour ce turbo. Au-delà, il risque de tourner trop vite."
            }
            if let cutoff {
                let near = raised.compactMap { cell -> Hit? in
                    let value = new(map, cell)
                    guard value > cutoff - TuningLimits.cutoffMargin else { return nil }
                    return Hit(cell: cell, value: value, limit: cutoff, excess: value, severity: value >= cutoff ? .block : .warning)
                }
                findings += report(.cutoff, map, near, unit: "mbar") { hit, position in
                    hit.severity == .block
                        ? "À \(position), la pression atteint la coupure de \(number(hit.limit)) mbar. Le moteur passerait en mode dégradé."
                        : "À \(position), il reste moins de 50 mbar avant la coupure de \(number(hit.limit)) mbar. Un petit dépassement suffirait à couper."
                }
            }
            return findings
        }
    }

    private func duration() -> [SafetyFinding] {
        of(.injectionDuration).flatMap { map -> [SafetyFinding] in
            let highest = map.values(in: original.firmware).joined().max() ?? 0
            let hits = moved(map).compactMap { cell -> Hit? in
                let value = new(map, cell)
                return value > highest + 1e-6 ? Hit(cell: cell, value: value, limit: highest, excess: value, severity: .block) : nil
            }
            return report(.duration, map, hits, unit: "°") { hit, position in
                "À \(position), l’injection dure \(number(hit.value, 1))°, plus que le maximum d’origine de \(number(hit.limit, 1))°. Aucune valeur plus longue n’est documentée."
            }
        }
    }

    private func injectionEnd() -> [SafetyFinding] {
        guard after.canTimeInjection, before.canTimeInjection else { return [] }
        let maps = of(.injectionStart).sorted { $0.key.index < $1.key.index }
        var findings: [SafetyFinding] = []
        for (index, map) in maps.enumerated() where before.starts.indices.contains(index) {
            func ends(_ model: EngineModel) -> [(cell: MapCell, value: Double)] {
                let grid = model.starts[index]
                return CellRange(all: map).cells.compactMap { cell in
                    model.injectionEnd(
                        start: grid.values[cell.row][cell.column], fuel: grid.columns[cell.column], speed: grid.rows[cell.row]
                    ).map { (cell, $0) }
                }
            }
            let stock = ends(before)
            let limit = stock.map(\.value).max() ?? 0
            let hits = zip(stock, ends(after)).compactMap { old, new -> Hit? in
                // Half a stored step of tolerance.
                new.value > limit + 0.012 && new.value > old.value
                    ? Hit(cell: new.cell, value: new.value, limit: limit, excess: new.value, severity: .block) : nil
            }
            findings += report(.injectionEnd, map, hits, unit: "° après PMH") { hit, position in
                "À \(position), l’injection finirait \(number(hit.value, 1))° après le point mort haut, contre \(number(hit.limit, 1))° au plus à l’origine. Le gazole brûlerait trop tard et chaufferait le turbo."
            }
        }
        // Raising the quantity also ends the injection later, inside the original tables.
        guard let limiter = of(.torqueLimiter).first, let hot = after.starts.last, let stockHot = before.starts.last else { return findings }
        func latest(_ model: EngineModel, _ grid: Grid) -> (speed: Double, value: Double)? {
            speeds().compactMap { speed in
                model.fullLoad(speed).flatMap { fuel in
                    model.injectionEnd(start: grid.value(speed, fuel), fuel: fuel, speed: speed).map { (speed, $0) }
                }
            }.max { $0.1 < $1.1 }
        }
        if let stock = latest(before, stockHot), let now = latest(after, hot), now.value > stock.value + 0.5 {
            let hit = Hit(
                cell: anchor(limiter, now.speed), value: now.value, limit: stock.value, excess: now.value, severity: .warning)
            findings += report(.injectionEnd, limiter, [hit], unit: "° après PMH") { hit, _ in
                "À pleine charge, l’injection finit \(number(hit.value, 1))° après le point mort haut, contre \(number(hit.limit, 1))° à l’origine. L’échappement sera plus chaud, et aucun capteur ne le surveille."
            }
        }
        return findings
    }

    /// Start of injection and turbo duty: distance from the original.
    private func shifts() -> [SafetyFinding] {
        func pass(_ kind: MapKind, _ rule: Rule, _ warning: Double, _ block: Double, _ message: @escaping (Hit, String) -> String)
            -> [SafetyFinding]
        {
            of(kind).flatMap { map -> [SafetyFinding] in
                let tolerance = abs(map.scale.factor) / 2
                let hits = moved(map).compactMap { cell -> Hit? in
                    let shift = new(map, cell) - old(map, cell)
                    guard abs(shift) >= warning - tolerance else { return nil }
                    let over = abs(shift) > block + tolerance
                    return Hit(
                        cell: cell, value: shift, limit: over ? block : warning, excess: abs(shift), severity: over ? .block : .warning)
                }
                return report(rule, map, hits, unit: map.scale.unit, message)
            }
        }
        return pass(.injectionStart, .injectionStart, TuningLimits.advanceWarning, TuningLimits.advanceBlock) { hit, position in
            "À \(position), l’avance bouge de \(number(hit.value, 1))°. Trop d’avance fait cogner le moteur, trop peu chauffe l’échappement. L’atelier s’arrête à 2°."
        }
            + pass(.boostDuty, .duty, TuningLimits.dutyWarning, TuningLimits.dutyBlock) { hit, position in
                "À \(position), la commande du turbo bouge de \(number(hit.value)) points. Un grand écart provoque des à-coups de pression. L’atelier s’arrête à 20 points."
            }
    }

    private func slopes() -> [SafetyFinding] {
        changed.filter { $0.lock == nil }.flatMap { map -> [SafetyFinding] in
            let stock = map.values(in: original.firmware)
            let now = map.values(in: firmware)
            let floor: Double = switch map.scale {
            case .fuel: 1
            case .pressure: 50
            case .duty: 5
            default: 0.5
            }
            var hits: [Hit] = []
            for (down, across) in [(1, 0), (0, 1)] {
                let pairs = CellRange(all: map).cells.filter {
                    $0.row + down < map.rowCount && $0.column + across < map.columnCount
                }
                func step(_ values: [[Double]], _ cell: MapCell) -> Double {
                    abs(values[cell.row + down][cell.column + across] - values[cell.row][cell.column])
                }
                let reference = max(pairs.map { step(stock, $0) }.max() ?? 0, floor)
                for cell in pairs {
                    let value = step(now, cell)
                    guard value > step(stock, cell) + 1e-6, value > reference * TuningLimits.slopeWarning else { continue }
                    let over = value > reference * TuningLimits.slopeBlock
                    let limit = reference * (over ? TuningLimits.slopeBlock : TuningLimits.slopeWarning)
                    hits.append(.init(cell: cell, value: value, limit: limit, excess: value / reference, severity: over ? .block : .warning))
                }
            }
            return report(.slope, map, hits, unit: map.scale.unit) { hit, position in
                "Vers \(position), deux cases voisines s’écartent de \(number(hit.value, map.scale.digits)) \(map.scale.unit). C’est plus raide que partout dans la carte d’origine : lisse la zone."
            }
        }
    }

    private func demand() -> [SafetyFinding] {
        guard touched(.driverWish, .torqueLimiter) != nil, let map = of(.driverWish).first, let rows = map.rows?.values,
            let limiter = after.limiter, let stockLimiter = before.limiter
        else { return [] }
        func allowed(_ grid: Grid, _ speed: Double) -> Double { grid.rows.map { grid.value($0, speed) }.max() ?? 0 }
        let stock = map.values(in: original.firmware)
        let now = map.values(in: firmware)
        let hits = rows.indices.compactMap { row -> Hit? in
            guard let wish = now[row].max(), let column = now[row].firstIndex(of: wish) else { return nil }
            let limit = allowed(limiter, rows[row])
            let excess = wish - limit
            let usual = max((stock[row].max() ?? 0) - allowed(stockLimiter, rows[row]), 0)
            guard excess > usual + 0.05 else { return nil }
            return Hit(
                cell: .init(row: row, column: column), value: wish, limit: limit, excess: excess,
                severity: excess > usual + TuningLimits.demandExcess ? .block : .warning)
        }
        return report(.demand, map, hits, unit: "mg/cp") { hit, position in
            "À \(position), la demande de \(number(hit.value, 1)) mg/cp dépasse le limiteur de couple, à \(number(hit.limit, 1)) mg/cp. Le bout de la pédale ne servirait plus à rien."
        }
    }

    private func injectorRange() -> [SafetyFinding] {
        guard let map = of(.torqueLimiter).first, let known = after.durations.compactMap({ $0.rows.max() }).min() else { return [] }
        let hits = speeds().compactMap { speed -> Hit? in
            guard let fuel = after.fullLoad(speed), let stock = before.fullLoad(speed), fuel > known + 1e-6, fuel > stock + 1e-6
            else { return nil }
            return Hit(cell: anchor(map, speed), value: fuel, limit: known, excess: fuel, severity: .block)
        }
        return report(.injectorRange, map, hits, unit: "mg/cp") { hit, _ in
            "\(number(hit.value, 1)) mg/cp dépassent la dernière quantité connue des cartes de durée, \(number(hit.limit, 1)) mg/cp. Le calculateur n’injecterait pas ce que tu affiches."
        }
    }
}
