import Foundation
import Testing

@testable import Tuning

/// Second implementation, written line by line from the research note with plain integers.
private func literal(_ bytes: [UInt8], _ start: Int, _ end: Int, _ seedA: Int, _ seedB: Int) -> UInt32 {
    func w(_ p: Int) -> Int { Int(bytes[p]) + 256 * Int(bytes[p + 1]) }
    func wrap(_ value: Int) -> Int { ((value % 65_536) + 65_536) % 65_536 }
    var a = seedA
    var b = seedB
    var p = start
    while true {
        a ^= w(p); p += 2
        let n = b % 16
        var carry = 0
        if n != 0 {
            for _ in 0..<n { a = wrap(a * 2) + a / 32_768 }
            carry = a % 2
        }
        b = wrap(b - w(p) - carry); p += 2
        b ^= a
        if p == end { break }
        a = wrap(a - w(p) + 0xDAAC); p += 2
        b ^= w(p); p += 2
        for _ in 0..<(a % 16) { b = b / 2 + (b % 2) * 32_768 }
        if p == end { break }
    }
    a = wrap(a - 0x8631 + 0xDAAC)
    b ^= 0xDF9B
    return UInt32(b) * 65_536 + UInt32(a)
}

@Suite struct ChecksumTests {
    @Test func matchesTheLiteralPort() {
        var random = SplitMix(state: 11)
        for round in 0..<12 {
            let bytes = (0..<Firmware.size / 8).map { _ in UInt8(truncatingIfNeeded: random.next()) }
            let firmware = Firmware(bytes: bytes)
            let start = Int(random.next() % 2_000) * 4
            let length = 4 * (Int(random.next() % 3_000) + 1 + round % 2)
            let mixed = Checksum.finish(Checksum.mix(firmware, start..<start + length, Checksum.common), Checksum.common)
            #expect(mixed == literal(bytes, start, start + length, 0x8631, 0xEFCD))
            let zero = Checksum.finish(Checksum.mix(firmware, start..<start + length, .init(a: 0, b: 0)), Checksum.common)
            #expect(zero == literal(bytes, start, start + length, 0, 0))
        }
    }

    @Test(arguments: [ChecksumVariant.rev1, .rev2]) func wholeFileMatchesTheLiteralPort(_ variant: ChecksumVariant) {
        let firmware = (variant == .rev1 ? Samples.first : Samples.ajm).firmware
        for region in variant.regions {
            let first = region.lowerBound == 0x10000
            let expected = literal(firmware.bytes, region.lowerBound, region.upperBound - 4, first ? 0 : 0x8631, first ? 0 : 0xEFCD)
            #expect(firmware.long(region.upperBound - 4) == expected)
        }
    }

    @Test func eachSampleHasOneVariant() {
        for (sample, variant, count) in [(Samples.first, ChecksumVariant.rev1, 11), (Samples.ajm, .rev2, 7), (Samples.y2002, .y2002, 11)] {
            #expect(sample.checksum.variant == variant)
            #expect(sample.checksum.best.regions.count == count)
            #expect(sample.checksum.best.regions.allSatisfy { $0.status == .correct })
        }
    }

    @Test func variant2002IsShownButLocked() {
        #expect(!Samples.y2002.isEditable)
        #expect(Samples.y2002.checksum.restriction?.contains("2002") == true)
        #expect(!Samples.y2002.maps.isEmpty)
    }

    @Test(arguments: [ChecksumVariant.rev1, .rev2, .y2002]) func oneFlippedBitIsSeenInEveryRegion(_ variant: ChecksumVariant) {
        var random = SplitMix(state: 5)
        let clean = [ChecksumVariant.rev1: Samples.first, .rev2: Samples.ajm, .y2002: Samples.y2002][variant]!.firmware
        for (index, region) in variant.regions.enumerated() {
            for _ in 0..<3 {
                var firmware = clean
                let address = region.lowerBound + Int(random.next() % UInt64(region.count))
                firmware.replace([firmware.bytes[address] ^ (1 << UInt8(random.next() % 8))], at: address)
                let seeds = variant == .y2002 ? Checksum.seeds2002(firmware) : nil
                #expect(firmware.long(region.upperBound - 4) != Checksum.value(firmware, region, variant, seeds), "région \(index)")
            }
        }
        var firmware = clean
        firmware.replace([firmware.bytes[0x20000] ^ 1], at: 0x20000)
        #expect(ChecksumReport(firmware).variant == nil)
        #expect(!Calibration(firmware).isEditable)
    }

    @Test func emptyBlocksAreIgnored() throws {
        for variant in [ChecksumVariant.rev1, .rev2] {
            let calibration = try Calibration(SyntheticImage.make(.ajm, variant: variant, blocks: [1, 3]))
            #expect(calibration.checksum.variant == variant)
            #expect(calibration.checksum.best.regions.contains { $0.status == .blank })
            #expect(calibration.blocks.map(\.isUsed) == [true, false, true])
            #expect(calibration.isEditable)
        }
    }

    @Test func unsignedRegionForbidsEditing() {
        var firmware = Samples.ajm.firmware
        firmware.write(long: 0xC3C3C3C3, at: 0x63FFC)
        let calibration = Calibration(firmware)
        #expect(calibration.checksum.best.regions.contains { $0.status == .unsigned })
        #expect(!calibration.isEditable)
    }

    @Test func missingSignatureForbidsEditing() {
        #expect(!Samples.altered { $0.replace(Array("V9.9".utf8), at: 0x58008) }.isEditable)
    }

    @Test func repairTouchesOnlyChangedRegions() {
        var firmware = Samples.ajm.firmware
        firmware.write(1_234, at: 0x65000)
        let fixed = Checksum.repair(&firmware, changed: [0x65000..<0x65002], variant: .rev2)
        #expect(fixed == [0x64000..<0x70000])
        #expect(ChecksumReport(firmware).variant == .rev2)
        let changed = Set(Samples.ajm.firmware.differences(with: firmware).joined())
        #expect(changed.isSubset(of: [0x65000, 0x65001, 0x6FFFC, 0x6FFFD, 0x6FFFE, 0x6FFFF]))
    }
}
