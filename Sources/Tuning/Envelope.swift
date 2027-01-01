import Foundation

/// The other rules look at the worst value of a map. These ones look at every cell: a map keeps the shape that makes it safe,
/// even when no value goes past the highest original one.
extension SafetyPass {
    func envelope() -> [SafetyFinding] { pedal() + cutoffSpeed() + altitudeFuel() + durations() + turboShape() }

    /// One step of the stored fuel, so that rounding is never a fault.
    private var crumb: Double { 0.015 }

    private func hit(_ cell: MapCell, _ value: Double, _ limit: Double) -> Hit {
        Hit(cell: cell, value: value, limit: limit, excess: value - limit, severity: .block)
    }

    /// Foot off, no fuel. Then the demand follows the pedal.
    private func pedal() -> [SafetyFinding] {
        guard let map = of(.driverWish).first, let pedal = map.columns?.values, touched(.driverWish) != nil else { return [] }
        let raised = moved(map).compactMap { cell -> Hit? in
            let part = pedal[cell.column] / 100
            let limit = old(map, cell) + (part <= 0.02 ? 0 : part * TuningLimits.pedalRaise)
            return new(map, cell) > limit + crumb ? hit(cell, new(map, cell), limit) : nil
        }
        var findings = report(.pedal, map, raised, unit: "mg/cp") { hit, position in
            pedal[hit.cell.column] <= 2
                ? "À \(position), la pédale est relâchée et la carte demanderait \(number(hit.value, 1)) mg/cp. La voiture accélérerait toute seule."
                : "À \(position), \(number(hit.value, 1)) mg/cp font trop réagir une pédale peu enfoncée. Reste sous \(number(hit.limit, 1)) mg/cp."
        }
        guard findings.isEmpty else { return findings }
        let falling = CellRange(all: map).cells.compactMap { cell -> Hit? in
            guard cell.column > 0 else { return nil }
            let left = MapCell(row: cell.row, column: cell.column - 1)
            guard old(map, cell) >= old(map, left) - crumb, new(map, cell) < new(map, left) - crumb else { return nil }
            return Hit(cell: cell, value: new(map, cell), limit: new(map, left), excess: new(map, left) - new(map, cell), severity: .block)
        }
        findings += report(.pedal, map, falling, unit: "mg/cp") { _, position in
            "À \(position), appuyer davantage donnerait moins de gazole. La demande doit suivre la pédale."
        }
        return findings
    }

    /// Past the speed of peak power, the fuel fades out: that is what protects the engine from overspeed.
    private func cutoffSpeed() -> [SafetyFinding] {
        let peak = speeds().compactMap { speed in before.fullLoad(speed).map { (speed, EngineModel.torque($0, speed) * speed) } }
            .max { $0.1 < $1.1 }?.0
        guard let peak else { return [] }
        return of(.driverWish, .torqueLimiter).flatMap { map -> [SafetyFinding] in
            let wish = map.kind == .driverWish
            guard let axis = (wish ? map.rows : map.columns)?.values, let anchor = axis.lastIndex(where: { $0 <= peak }) else { return [] }
            let hits = moved(map).compactMap { cell -> Hit? in
                guard axis[wish ? cell.row : cell.column] > peak else { return nil }
                let top = wish ? MapCell(row: anchor, column: cell.column) : MapCell(row: cell.row, column: anchor)
                let ratio = old(map, top) > 0 ? max(new(map, top) / old(map, top), 1) : 1
                let limit = old(map, cell) * ratio
                return new(map, cell) > limit + crumb ? hit(cell, new(map, cell), limit) : nil
            }
            return report(.overspeed, map, hits, unit: "mg/cp") { hit, position in
                "À \(position), le gazole doit décroître comme à l’origine : c’est ce qui empêche le surrégime. Reste sous \(number(hit.limit, 1)) mg/cp."
            }
        }
    }

    /// Thin air: the original reduction stays.
    private func altitudeFuel() -> [SafetyFinding] {
        guard let map = of(.torqueLimiter).first, let rows = map.rows?.values, let top = rows.indices.max(by: { rows[$0] < rows[$1] }) else { return [] }
        let hits = moved(map).compactMap { cell -> Hit? in
            guard cell.row != top else { return nil }
            let sea = MapCell(row: top, column: cell.column)
            let ratio = old(map, sea) > 0 ? max(new(map, sea) / old(map, sea), 1) : 1
            let limit = old(map, cell) * ratio
            return new(map, cell) > limit + crumb ? hit(cell, new(map, cell), limit) : nil
        }
        return report(.altitude, map, hits, unit: "mg/cp") { hit, position in
            "À \(position), l’air est moins dense et le limiteur doit rester réduit comme à l’origine. Reste sous \(number(hit.limit, 1)) mg/cp."
        }
    }

    /// Zero fuel means a closed injector. Everywhere else the opening stays near the original.
    private func durations() -> [SafetyFinding] {
        of(.injectionDuration).flatMap { map -> [SafetyFinding] in
            guard let fuel = map.rows?.values, changed.contains(where: { $0.id == map.id }) else { return [] }
            let step = abs(map.scale.factor)
            var hits = moved(map).compactMap { cell -> Hit? in
                let stock = old(map, cell), value = new(map, cell)
                let room = fuel[cell.row] <= 0 ? 0 : stock * TuningLimits.durationShift + step
                guard abs(value - stock) > room + step / 2 else { return nil }
                return Hit(cell: cell, value: value, limit: value > stock ? stock + room : stock - room, excess: abs(value - stock) - room, severity: .block)
            }
            hits += CellRange(all: map).cells.compactMap { cell in
                guard cell.row > 0 else { return nil }
                let less = MapCell(row: cell.row - 1, column: cell.column)
                guard old(map, cell) >= old(map, less), new(map, cell) < new(map, less) - step else { return nil }
                return Hit(cell: cell, value: new(map, cell), limit: new(map, less), excess: 0, severity: .block)
            }
            return report(.durationShape, map, hits, unit: "°") { hit, position in
                if fuel[hit.cell.row] <= 0 { return "À \(position), aucune injection n’est demandée : l’injecteur doit rester fermé, sinon le moteur peut s’emballer." }
                if hit.excess == 0 { return "À \(position), une quantité plus grande ouvrirait l’injecteur moins longtemps. La durée doit croître avec la quantité." }
                return "À \(position), la durée s’éloigne de plus de 10 % de l’origine. Le calculateur n’injecterait plus ce qu’il affiche. Vise \(number(hit.limit, 2))°."
            }
        }
    }

    /// Low speed, high speed and altitude have lower limits than the best cell of the map, for the health of the turbo.
    private func turboShape() -> [SafetyFinding] {
        of(.boostTarget, .boostLimit).flatMap { map -> [SafetyFinding] in
            let highest = map.values(in: original.firmware).joined().max() ?? 0
            let margin = max(self.turbo.ceiling(original: highest) - highest, 0)
            let rows = map.rows?.values ?? []
            let ratio = CellRange(all: map).cells.map { old(map, $0) / max(rows[$0.row], 1) }.max() ?? 0
            let hits = moved(map).compactMap { cell -> Hit? in
                let stock = old(map, cell)
                guard new(map, cell) > stock else { return nil }
                var limit = stock + margin
                if map.kind == .boostLimit {
                    let air = rows[cell.row]
                    limit = stock + margin * min(max((air - TuningLimits.thinAir) / (1_000 - TuningLimits.thinAir), 0), 1)
                    if self.turbo != .gt1749vb { limit = max(stock, min(limit, ratio * air)) }
                }
                return new(map, cell) > limit + 0.5 ? hit(cell, new(map, cell), limit) : nil
            }
            return report(.turboShape, map, hits, unit: "mbar") { hit, position in
                "À \(position), l’origine demande moins de pression pour ménager le turbo. Reste sous \(number(hit.limit.rounded(.down))) mbar."
            }
        }
    }

    /// A map found by its shape alone is checked by the owner before it leaves.
    func recognition() -> [SafetyFinding] {
        changed.filter { $0.lock == nil && $0.confidence < .certain }.map { map in
            SafetyFinding(
                rule: .recognition, severity: .warning, block: block, map: map.id, mapTitle: map.title, cells: [], value: nil, limit: nil, unit: "",
                message: "« \(map.title) » est reconnue à sa forme et à ses plages, sans identifiant pour le confirmer. Compare ses valeurs d’origine avec un autre outil avant d’écrire.")
        }
    }
}
