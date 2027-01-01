import Foundation
import Testing

@testable import Tuning

@Suite struct MapTests {
    @Test(arguments: SyntheticImage.Engine.allCases) func everyMapIsFound(_ engine: SyntheticImage.Engine) {
        let calibration = engine == .ajm ? Samples.ajm : Samples.asz
        #expect(calibration.restrictions.isEmpty)
        for block in 1...3 {
            let kinds = Dictionary(grouping: calibration.maps(in: block), by: \.kind).mapValues(\.count)
            #expect(kinds == [
                .driverWish: 1, .torqueLimiter: 1, .smokeLimiter: 1, .boostTarget: 1, .boostLimit: 1, .boostDuty: 1,
                .injectionDuration: 6, .durationSelector: 1, .injectionStart: 10, .injectionStartLimit: 1, .recirculation: 1,
                .startFuel: 1, .idleSpeed: 1, .airSensor: 1, .smokeSource: 1, .boostCutoff: 1,
            ])
        }
        let wish = calibration.the(.driverWish)
        #expect(wish.rowCount == (engine == .ajm ? 16 : 13) && wish.columnCount == (engine == .ajm ? 8 : 11))
    }

    @Test func bothLayoutsHoldTheSameMaps() {
        #expect(Samples.first.isEditable)
        #expect(Samples.first.maps.map(\.key) == Samples.ajm.maps.map(\.key))
        #expect(Samples.first.the(.driverWish).address - 0x50000 == Samples.ajm.the(.driverWish).address - 0x58000)
    }

    @Test func mapsNeverOverlapNorTouchChecksums() {
        for calibration in [Samples.ajm, Samples.asz, Samples.first] {
            for (map, next) in zip(calibration.maps, calibration.maps.dropFirst()) { #expect(map.range.upperBound <= next.range.lowerBound) }
            for region in calibration.checksum.best.regions {
                #expect(!calibration.maps.contains { $0.range.overlaps(region.slot) })
            }
        }
    }

    @Test func axisOrderAndFactors() {
        let calibration = Samples.ajm
        let wish = calibration.the(.driverWish)
        #expect(wish.rows?.scale.title == "Régime")
        #expect(wish.columns?.values.last == 100)
        let corner = wish.value(calibration.firmware, row: 6, column: 7)
        #expect(abs(corner - 47.5) < 0.01)
        // Second column sits two bytes further, second row one full row further.
        #expect(wish.address(row: 0, column: 1) == wish.address + 2)
        #expect(wish.address(row: 1, column: 0) == wish.address + 16)
        #expect(Double(calibration.firmware.signed(wish.address(row: 6, column: 7))) * 0.01 == corner)

        let duration = calibration.the(.injectionDuration)
        #expect(duration.rows?.scale.unit == "mg/cp")
        #expect(duration.columns?.scale.unit == "tr/min")
        #expect(abs(duration.value(calibration.firmware, row: 10, column: 6) - (2 + 46 * 0.295)) < 0.02)

        let limiter = calibration.the(.torqueLimiter)
        #expect(limiter.rows?.values == [700, 850, 1_000])
        let starts = calibration.maps(.injectionStart, in: 1)
        #expect(starts.compactMap(\.temperature).map { $0.rounded() } == [-20, -10, 0, 10, 20, 35, 50, 65, 80, 95])
        #expect(calibration.the(.boostCutoff).value(calibration.firmware, row: 0, column: 0) == 2_350)
        #expect(calibration.the(.smokeLimiter).columns?.values.first == 250)
    }

    @Test func scales() {
        #expect(MapScale.advance.physical(0) == 78)
        #expect(MapScale.duty.physical(0) == 100)
        #expect(MapScale.duty.physical(10_000) == 0)
        #expect(MapScale.fuel.raw(400) == nil)
        #expect(MapScale.fuel.raw(.nan) == nil)
        #expect(MapScale.fuel.raw(-.infinity) == nil)
        #expect(MapScale.fuel.text(47.5) == "47,5 mg/cp")
        for scale in [MapScale.fuel, .advance, .duration, .duty, .pressure, .temperature] {
            for raw in [Int16(0), 1, 999, 3_328, 31_999] { #expect(scale.raw(scale.physical(raw)) == raw) }
        }
    }

    @Test func everyCardIsWritten() {
        for kind in MapKind.allCases {
            #expect(!kind.title.isEmpty && kind.purpose.count > 20)
        }
        for kind in [MapKind.recirculation, .boostCutoff, .boostByTemperature, .startFuel, .smokeSource, .injectionStartLimit, .idleSpeed, .unknown] {
            #expect(kind.lock != nil)
        }
        #expect(Set(Samples.ajm.maps(in: 1).filter { $0.lock == nil }.map(\.kind)) == [
            .driverWish, .torqueLimiter, .smokeLimiter, .boostTarget, .boostLimit, .boostDuty, .injectionDuration, .injectionStart,
        ])
    }

    @Test func cellsAndAddresses() {
        for map in Samples.ajm.maps {
            for cell in [MapCell(row: 0, column: 0), .init(row: map.rowCount - 1, column: map.columnCount - 1)] {
                let address = map.address(row: cell.row, column: cell.column)
                #expect(map.cell(at: address) == cell)
                #expect(map.cell(at: address + 1) == nil)
                #expect(Samples.ajm.map(at: address)?.id == map.id)
            }
            #expect(map.cell(at: map.range.upperBound) == nil)
        }
        #expect(Samples.ajm.map(at: 0) == nil)
    }

    @Test func twins() throws {
        let map = Samples.ajm.the(.driverWish)
        #expect(Samples.ajm.twins(of: map).map(\.relation) == [.identical, .identical])
        let other = Samples.altered { $0.write(999, at: Samples.ajm.the(.driverWish, 2).address) }
        #expect(other.twins(of: other.the(.driverWish)).map(\.relation) == [.differentValues, .identical])
        #expect(other.isEditable)
        let axis = try #require(Samples.ajm.the(.driverWish, 3).rows)
        let shifted = Samples.altered { $0.write(760, at: axis.address + 6) }
        #expect(shifted.twins(of: shifted.the(.driverWish)).map(\.relation) == [.identical, .differentAxes])
    }

    @Test func differentStructuresForbidEditing() throws {
        let axis = try #require(Samples.ajm.the(.boostLimit, 2).rows)
        // An identifier outside the known families hides the map in one block only.
        let calibration = Samples.altered { $0.write(0x1234, at: axis.address) }
        #expect(calibration.checksum.variant == .rev2)
        #expect(calibration.restrictions.contains { $0.contains("structure") })
    }

    @Test func missingDurationLocksThemAll() throws {
        let calibration = Samples.altered { firmware in
            for block in 1...3 { firmware.write(0x1234, at: Samples.ajm.the(.injectionDuration, block, index: 2).rows!.address) }
        }
        let durations = calibration.maps(.injectionDuration, in: 1)
        #expect(durations.count == 5)
        #expect(durations.allSatisfy { $0.lock != nil && $0.confidence == .doubtful })
    }

    @Test func wrongRangeIsDoubtful() {
        let calibration = Samples.altered { firmware in
            for block in 1...3 { firmware.write(-20_000, at: Samples.ajm.the(.boostTarget, block).address) }
        }
        let map = calibration.the(.boostTarget)
        #expect(map.confidence == .doubtful)
        #expect(calibration.lock(of: map) != nil)
    }

    /// Three-axis layout, selector first, with the start of the tables at a given distance.
    private func selectorFirst(_ count: Int, gap: Int) -> (tables: [RawTable], start: Int) {
        var firmware = Firmware(bytes: [UInt8](repeating: 0xC3, count: Firmware.size))
        var position = 0x59000
        func put(_ words: [Int16]) {
            for word in words {
                firmware.write(word, at: position)
                position += 2
            }
        }
        let family = Int16(bitPattern: 0xEC00)
        put([family, 3, 1_000, 2_000, 3_000, family, 2, 10, 20])
        let start = position + gap
        put([family, Int16(count)] + (1...count).map { Int16($0 * 100) } + (0..<count).map { Int16($0 * 256) })
        position = start
        put((0..<count * 6).map { Int16($0 + 5_000) })
        let scanner = MapScanner(firmware: firmware, window: 0x58000..<0x64000, reserved: [])
        return (scanner.tables().filter { $0.columns != nil }, start)
    }

    /// Two published lengths for the selector: the following bytes decide.
    @Test(arguments: [(2, 12), (2, 16), (3, 16), (4, 20), (8, 36)]) func selectorBeforeTables(_ count: Int, _ gap: Int) {
        let (tables, start) = selectorFirst(count, gap: gap)
        #expect(tables.map(\.address) == (0..<count).map { start + 12 * $0 })
        #expect(tables.map(\.run) == Array(repeating: count, count: count))
        #expect(!tables.contains { !$0.proven })
    }

    /// Tables that overwrite the selector match no known layout.
    @Test func overlappingSelectorIsNeverProven() {
        #expect(selectorFirst(4, gap: 16).tables.contains { !$0.proven })
    }

    @Test func analysisIsFast() throws {
        let data = SyntheticImage.make()
        let clock = ContinuousClock()
        let times = try (0..<5).map { _ in try clock.measure { _ = try Calibration(data) } }
        let time = try #require(times.min())
        print("analyse complète :", time)
        #if !DEBUG
            #expect(time < .milliseconds(200))
        #endif
    }
}
