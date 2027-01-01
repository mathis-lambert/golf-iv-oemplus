import Foundation

/// Repeatable random numbers for the sample program.
struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

/// Builds a plausible file from formulas. Nothing in it comes from a real car.
public enum SyntheticImage {
    public enum Engine: String, CaseIterable, Sendable {
        case ajm, asz
        public var title: String { self == .ajm ? "Démo type AJM, 115 ch" : "Démo type ASZ, 130 ch" }
        var fuel: Double { self == .ajm ? 47.5 : 51.5 }
        var boost: Double { self == .ajm ? 2_110 : 2_220 }
        var cutoff: Int16 { self == .ajm ? 2_350 : 2_450 }
        var reference: String { self == .ajm ? "DEMO906019AJ" : "DEMO906019AZ" }
    }

    /// `blocks` lists the used calibration blocks, from 1 to 3.
    public static func make(
        _ engine: Engine = .ajm, variant: ChecksumVariant = .rev2, blocks: Set<Int> = [1, 2, 3]
    ) -> Data {
        var firmware = Firmware(bytes: [UInt8](repeating: Firmware.filler, count: Firmware.size))
        program(&firmware, variant)
        for (index, base) in variant.bases.enumerated() where blocks.contains(index + 1) {
            if variant.lead > 0 {
                firmware.replace([UInt8]((0..<128).flatMap { _ in "DEMO DATA ".utf8 }), at: base - variant.lead)
            }
            calibration(&firmware, base, engine, number: index + 2, automatic: index == 2)
        }
        seal(&firmware, variant)
        return firmware.data
    }

    private static func program(_ firmware: inout Firmware, _ variant: ChecksumVariant) {
        var random = SplitMix(state: 0x44454D4F)
        for range in [0..<0xC000, 0x10100..<0x13000, 0x14000..<0x48000] {
            firmware.replace((0..<range.count).map { _ in UInt8(truncatingIfNeeded: random.next()) }, at: range.lowerBound)
        }
        firmware.replace(Array("1037DEMO01".utf8), at: 0x10042)
    }

    static func seal(_ firmware: inout Firmware, _ variant: ChecksumVariant) {
        let seeds = variant == .y2002 ? Checksum.seeds2002(firmware) : nil
        for region in variant.regions where !firmware.isBlank(region) {
            firmware.write(long: Checksum.value(firmware, region, variant, seeds), at: region.upperBound - 4)
        }
    }

    // MARK: Calibration block

    private struct Writer {
        var firmware: Firmware
        var position: Int

        mutating func word(_ value: Int) {
            firmware.write(Int16(truncatingIfNeeded: value), at: position)
            position += 2
        }
        mutating func bytes(_ content: [UInt8]) {
            firmware.replace(content, at: position)
            position += content.count
        }
        mutating func axis(_ identifier: Int, _ scale: MapScale, _ values: [Double]) {
            word(identifier)
            word(values.count)
            for value in values { word(Int(scale.raw(value) ?? 0)) }
        }
        mutating func table(
            _ kind: MapKind, _ first: Int, _ rows: [Double], _ second: Int, _ columns: [Double], _ value: (Double, Double) -> Double
        ) {
            axis(first, kind.axes.0, rows)
            axis(second, kind.axes.1, columns)
            data(kind, rows, columns, value)
            position += 16
        }
        mutating func data(_ kind: MapKind, _ rows: [Double], _ columns: [Double], _ value: (Double, Double) -> Double) {
            for row in rows { for column in columns { word(Int(kind.value.raw(value(row, column)) ?? 0)) } }
        }
    }

    private static func curve(_ points: [(Double, Double)], _ x: Double) -> Double {
        let (index, ratio) = Grid.locate(points.map(\.0), x)
        let next = points[min(index + 1, points.count - 1)].1
        return points[index].1 + (next - points[index].1) * ratio
    }

    private static func calibration(
        _ firmware: inout Firmware, _ base: Int, _ engine: Engine, number: Int, automatic: Bool
    ) {
        firmware.replace(Array("V4.1".utf8), at: base + 8)
        let marking = "\(engine.reference)1,9l R4 EDC  \(automatic ? "AG" : "SG")  0001"
        firmware.replace(Array(marking.utf8), at: base + 0x80 - 20)
        firmware.replace(Array("0281DEMO01".utf8), at: base + 0x80 + 23)

        var out = Writer(firmware: firmware, position: base + 0x1000)
        out.word(0x0001)
        out.word(0x1008)
        out.position = base + 0x1008
        out.word(number)
        out.position = base + 0x1100

        let full: [(Double, Double)] = [
            (0, 0.60), (1_000, 0.66), (1_250, 0.78), (1_500, 0.90), (1_900, 1), (3_000, 1), (3_500, 0.98), (4_000, 0.94),
            (4_250, 0.86), (4_500, 0.64), (4_800, 0.24), (5_200, 0),
        ]
        func load(_ speed: Double) -> Double { engine.fuel * curve(full, speed) }
        let speeds: [Double] = [0, 750, 1_000, 1_250, 1_500, 1_750, 1_900, 2_250, 2_500, 3_000, 3_500, 4_000, 4_250, 4_500, 4_800, 5_200]
        let quantities: [Double] = [0, 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60]
        let running = Array(speeds.dropFirst()) + [5_400]

        // Driver demand.
        let pedal: [Double] = engine == .ajm ? [0, 10, 20, 35, 50, 70, 85, 100] : [0, 5, 10, 20, 30, 40, 50, 60, 75, 90, 100]
        let demandSpeeds = engine == .ajm ? speeds : [0, 750, 1_000, 1_250, 1_500, 1_900, 2_500, 3_000, 3_500, 4_000, 4_500, 4_800, 5_200]
        out.table(.driverWish, 0xEC3A, demandSpeeds, 0xC094, pedal) { speed, pedal in
            let part = pow(pedal / 100, 0.8)
            return max(load(speed) * part - (1 - part) * speed / 400, 0)
        }
        // Torque limiter.
        out.table(.torqueLimiter, 0xC056, [700, 850, 1_000], 0xEC3A,
                  [0, 500, 750, 1_000, 1_250, 1_500, 1_750, 1_900, 2_000, 2_250, 2_500, 2_750, 3_000, 3_500, 4_000, 4_250, 4_500, 4_800, 5_000, 5_200]) {
            pressure, speed in load(speed) * (0.7 + 0.3 * (pressure - 700) / 300)
        }
        // Smoke limiter.
        out.table(.smokeLimiter, 0xF99E, running, 0xDA6C, [250, 300, 350, 400, 450, 500, 550, 600, 700, 800, 900, 1_000, 1_100]) {
            speed, air in min(air / (speed < 1_200 ? 19.5 : 18.4), engine.fuel + 4)
        }
        // Boost.
        let boost: [(Double, Double)] = [(750, 0.05), (1_000, 0.18), (1_250, 0.45), (1_500, 0.75), (1_900, 1), (3_000, 1), (4_000, 0.92), (4_500, 0.8), (5_400, 0.6)]
        out.table(.boostTarget, 0xEC3A, running, 0xC1B0 - 0x100, [0, 5, 10, 15, 20, 27, 34, 41, 48, 55]) { speed, fuel in
            1_010 + (engine.boost - 1_010) * curve(boost, speed) * min(pow(fuel / 45, 0.9), 1)
        }
        out.table(.boostLimit, 0xC056, [600, 650, 700, 750, 800, 850, 900, 950, 1_000, 1_050], 0xEC3A,
                  [1_000, 1_250, 1_500, 1_900, 2_500, 3_000, 3_500, 4_000, 4_500, 5_000]) { pressure, speed in
            engine.boost + 40 - max(1_000 - pressure, 0) * 1.1 - max(speed - 3_500, 0) * 0.1 - max(1_900 - speed, 0) * 0.2
        }
        out.table(.boostDuty, 0xEC3A, running, 0xEA74, quantities) { speed, fuel in
            min(max(82 - speed / 110 - fuel * 0.35, 12), 80)
        }
        // Injection durations, their selector, then ten starts of injection.
        for index in 0..<6 {
            out.table(.injectionDuration, 0xC500 + index, [0, 2, 5, 8, 12, 16, 20, 25, 30, 38, 46, 54, 62], 0xEC3A,
                      [500, 750, 1_000, 1_250, 1_500, 1_750, 2_000, 2_250, 2_500, 3_000, 3_500, 4_000, 4_500, 5_000, 5_400]) { fuel, speed in
                fuel <= 0 ? 0 : (2 + fuel * (0.16 + speed / 4_000 * 0.27)) * (1 + 0.025 * Double(index))
            }
        }
        let selection = [27.0, 21, 15, 9, 3, -3]
        out.axis(0xECB4, .advance, selection)
        for index in selection.indices { out.word(index * 256) }
        out.position += 16
        out.axis(0xEA3C, .speed, speeds)
        let startFuel = quantities + [65]
        out.axis(0xE9B2, .fuel, startFuel)
        let temperatures: [Double] = [-20, -10, 0, 10, 20, 35, 50, 65, 80, 95]
        for temperature in temperatures {
            out.data(.injectionStart, speeds, startFuel) { speed, fuel in
                -1 + speed / 4_000 * 15 + fuel / 50 * 5 + (95 - temperature) * 0.04
            }
        }
        out.axis(0xC104, .temperature, temperatures)
        for index in temperatures.indices { out.word(index * 256) }
        out.position += 16
        out.table(.injectionStartLimit, 0xEC3A, speeds.dropLast(2), 0xC104, [-30, -20, -10, 0, 10, 20, 35, 50, 65, 80, 100]) {
            speed, temperature in 10 + speed / 4_000 * 16 + (100 - temperature) * 0.03
        }
        // Read-only maps.
        out.table(.recirculation, 0xEC3A, speeds, 0xC0A8, quantities) { speed, fuel in min(230 + fuel * 11 + speed / 40, 1_000) }
        out.table(.startFuel, 0xEC3A, [0, 100, 200, 300, 400, 500, 600, 700, 800], 0xC104, [-30, -20, -10, 0, 10, 20, 35, 50, 65, 80]) {
            speed, temperature in max(70 - temperature * 0.5 - speed * 0.03, 8)
        }
        out.axis(0xC104, .temperature, [0, 60])
        out.word(980)
        out.word(903)
        out.position += 16
        out.axis(0xE922, .raw, (0..<32).map { Double($0) * 32 })
        for index in 0..<32 { out.word(index * index * 12) }
        out.position += 16
        // Smoke source, then boost cutoff.
        out.bytes([0x41, 0x02, 0, 0, 0, 1, 1, 0])
        out.position += 16
        out.bytes([0xD2, 0, 0xFC, 0x03, 0, 0, 0, 0, 0x04, 0, 0x11, 0x22, 0x33, 0xC3, 0, 0])
        out.word(Int(engine.cutoff))
        firmware = out.firmware
    }
}
