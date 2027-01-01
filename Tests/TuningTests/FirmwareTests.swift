import Foundation
import Testing

@testable import Tuning

@Suite struct FirmwareTests {
    @Test func refusesOtherSizes() {
        let whole = SyntheticImage.make()
        #expect(throws: FirmwareError.empty) { try Firmware(Data()) }
        for size in [1, 0x40000, 0x7FFFF, 0x80001, 0x100000] {
            let data = Data((whole + whole).prefix(size))
            #expect(throws: FirmwareError.wrongSize(size)) { try Firmware(data) }
        }
    }

    @Test(arguments: [UInt8(0xFF), 0xC3, 0x00]) func refusesBlank(_ byte: UInt8) {
        #expect(throws: FirmwareError.blank) { try Firmware(Data(repeating: byte, count: Firmware.size)) }
    }

    @Test(arguments: [ChecksumVariant.rev1, .rev2]) func refusesSwappedBytes(_ variant: ChecksumVariant) {
        var bytes = [UInt8](SyntheticImage.make(variant: variant))
        for index in stride(from: 0, to: bytes.count, by: 2) { bytes.swapAt(index, index + 1) }
        #expect(throws: FirmwareError.swapped) { try Firmware(Data(bytes)) }
    }

    @Test func readsLittleEndianFromSlices() throws {
        var data = Data([0xAA]) + SyntheticImage.make()
        data = data.dropFirst()
        let firmware = try Firmware(data)
        #expect(firmware.word(0x10042) == 0x3031)
        #expect(firmware.sha256 == Samples.ajm.sha256)
        #expect(firmware.sha256.count == 64)
    }

    @Test func noiseNeverOpensForEditing() throws {
        var random = SplitMix(state: 7)
        for _ in 0..<4 {
            let noise = Data((0..<Firmware.size).map { _ in UInt8(truncatingIfNeeded: random.next()) })
            let calibration = try Calibration(noise)
            #expect(!calibration.isEditable)
            #expect(calibration.identity.family == .unknown)
        }
    }

    /// Noise inside a file that still carries valid markings, so the scanner itself is exercised.
    @Test func noisyCalibrationNeverCrashesNorOpens() {
        var random = SplitMix(state: 21)
        for round in 0..<4 {
            let calibration = Samples.altered { firmware in
                for base in [0x58000, 0x64000, 0x70000] {
                    for address in base + 0x1000..<base + 0xBF00 where round < 2 || random.next() % 97 == 0 {
                        firmware.replace([UInt8(truncatingIfNeeded: random.next())], at: address)
                    }
                }
            }
            #expect(calibration.checksum.variant == .rev2)
            #expect(!calibration.isEditable)
        }
    }

    @Test func damagedFilesStayReadOnly() {
        var random = SplitMix(state: 3)
        for _ in 0..<6 {
            var firmware = Samples.ajm.firmware
            let start = Int(random.next() % 0x60000) + 0x14000
            let count = min(4_096, 0x7BFF0 - start)
            firmware.replace([UInt8](repeating: 0xFF, count: max(count, 16)), at: min(start, 0x7BFE0))
            let calibration = Calibration(firmware)
            #expect(!calibration.isEditable)
            #expect(calibration.checksum.restriction != nil)
        }
    }

    @Test func identity() {
        let identity = Samples.ajm.identity
        #expect(identity.family == .edc15p)
        #expect(identity.isDemo)
        #expect(identity.reference == "DEMO906019AJ")
        #expect(identity.engine == "1,9l R4")
        #expect(identity.versions.map(\.text) == ["SG0001", "SG0001", "AG0001"])
        #expect(identity.hardware.map(\.text) == ["0281DEMO01", "0281DEMO01", "0281DEMO01"])
        #expect(identity.softwareNumber == "1037DEMO01")
        #expect(identity.conflicts.isEmpty)
        #expect(identity.notes.count == 1)
        #expect(Samples.ajm.blocks.map(\.gearbox) == [.manual, .manual, .automatic])
        #expect(Samples.ajm.blocks.map(\.number) == [2, 3, 4])
    }

    private func marked(_ references: [String]) -> Calibration {
        Samples.altered { firmware in
            for (base, reference) in zip([0x58000, 0x64000, 0x70000], references) {
                firmware.replace(Array(reference.padding(toLength: 12, withPad: " ", startingAt: 0).utf8), at: base + 0x80 - 20)
            }
        }
    }

    @Test func families() {
        let known = marked(["038906019AJ", "038906019AJ", "038906019AJ"])
        #expect(known.identity.family == .edc15p)
        #expect(!known.identity.isDemo)
        #expect(known.isEditable)
        for suffix in ["H", "BJ"] {
            let early = marked(Array(repeating: "038906019\(suffix)", count: 3))
            #expect(early.identity.family == .edc15p6)
            #expect(!early.isEditable && early.maps.isEmpty)
        }
        #expect(marked(Array(repeating: "038906012AB", count: 3)).identity.family == .edc15v)
        #expect(marked(Array(repeating: "045906019XX", count: 3)).identity.family == .unknown)
    }

    @Test func mixedReferencesForbidEditing() {
        let mixed = marked(["038906019AJ", "038906019AJ", "038906019CJ"])
        #expect(mixed.identity.conflicts.count == 1)
        #expect(mixed.checksum.variant == .rev2)
        #expect(!mixed.isEditable)
    }

    @Test func petrolIsRecognised() {
        let petrol = Samples.altered { $0.replace(Array(" 0261207436 ME7.5 ".utf8), at: 0x13800) }
        #expect(petrol.identity.family == .me7)
        #expect(!petrol.isEditable)
    }
}
