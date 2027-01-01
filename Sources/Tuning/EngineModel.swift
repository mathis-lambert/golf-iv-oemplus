import Foundation

/// The maps of one block, ready to be read together.
struct EngineModel {
    let demand, limiter, target, ceiling, selector: Grid?
    /// Fuel allowed from air mass, then from boost pressure.
    let byAir: [Grid]
    let byPressure: [Grid]
    let durations: [Grid]
    let originalDurations: [Grid]
    let starts: [Grid]

    init(_ calibration: Calibration, _ firmware: Firmware, block: Int) {
        let maps = calibration.maps(in: block).filter { $0.confidence >= .probable }
        func grids(_ kind: MapKind, _ source: Firmware) -> [Grid] {
            maps.filter { $0.kind == kind }.sorted { $0.key.index < $1.key.index }.compactMap { Grid($0, in: source) }
        }
        demand = grids(.driverWish, firmware).first
        limiter = grids(.torqueLimiter, firmware).first
        target = grids(.boostTarget, firmware).first
        ceiling = grids(.boostLimit, firmware).first
        selector = grids(.durationSelector, firmware).first
        byAir = grids(.smokeLimiter, firmware) + grids(.fuelByAir, firmware)
        byPressure = grids(.fuelByPressure, firmware)
        durations = grids(.injectionDuration, firmware)
        originalDurations = grids(.injectionDuration, calibration.firmware)
        starts = grids(.injectionStart, firmware)
    }

    var canLimitFuel: Bool { demand != nil && limiter != nil && !(byAir.isEmpty && byPressure.isEmpty) }
    var canTimeInjection: Bool { durations.count == 6 && starts.count == 10 && selector != nil }

    /// Fuel really delivered compared with the displayed quantity. Worst case over all duration maps.
    func delivery(_ fuel: Double, _ speed: Double) -> Double {
        let ratios = zip(durations, originalDurations).compactMap { new, old -> Double? in
            let before = old.value(fuel, speed)
            return before > 0.5 ? new.value(fuel, speed) / before : nil
        }
        return ratios.max() ?? 1
    }

    /// Full throttle quantity before the smoke limiters. The most generous altitude row counts.
    func fullLoad(_ speed: Double) -> Double? {
        guard let demand, let limiter else { return nil }
        let wish = demand.columns.map { demand.value(speed, $0) }.max() ?? 0
        let allowed = limiter.rows.map { limiter.value($0, speed) }.max() ?? 0
        return min(wish, allowed)
    }

    func boost(_ speed: Double, _ fuel: Double) -> Double? {
        guard let target else { return nil }
        let wanted = target.value(speed, fuel)
        guard let ceiling else { return wanted }
        return min(wanted, ceiling.value(ceiling.rows.max() ?? 0, speed))
    }

    /// End of injection in degrees after top dead centre, positive when late.
    func injectionEnd(start: Double, fuel: Double, speed: Double) -> Double? {
        guard let selector, !durations.isEmpty else { return nil }
        let number = min(max(selector.value(start), 0), Double(durations.count - 1))
        let low = durations[Int(number.rounded(.down))].value(fuel, speed)
        let high = durations[Int(number.rounded(.up))].value(fuel, speed)
        return (low + high) / 2 - start
    }

    static func torque(_ fuel: Double, _ speed: Double) -> Double {
        let table = TuningLimits.efficiency
        let (index, ratio) = Grid.locate(table.map(\.speed), speed)
        let next = table[min(index + 1, table.count - 1)].part
        return fuel * TuningLimits.torquePerFuel * (table[index].part + (next - table[index].part) * ratio)
    }
}
