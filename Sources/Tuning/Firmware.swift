import CryptoKit
import Foundation

/// Why a file cannot be opened at all.
public enum FirmwareError: Error, Hashable, Sendable, LocalizedError {
    case empty
    case wrongSize(Int)
    case blank
    case swapped

    public var errorDescription: String? {
        switch self {
        case .empty: "Ce fichier est vide."
        case .wrongSize(let size) where size == 0x40000:
            "Ce fichier fait 256 Ko : il vient d’un calculateur plus ancien. L’atelier n’ouvre que les fichiers complets de 512 Ko."
        case .wrongSize(let size) where size == 0x100000:
            "Ce fichier fait 1 Mo : il vient d’un autre calculateur. L’atelier n’ouvre que les fichiers complets de 512 Ko."
        case .wrongSize(let size):
            "Ce fichier fait \(size) octets au lieu de \(Firmware.size). Il est incomplet, ou ce n’est pas une lecture complète du calculateur."
        case .blank: "Ce fichier ne contient presque que du remplissage : la lecture a échoué. Relis le calculateur."
        case .swapped:
            "Les octets de ce fichier sont inversés deux par deux. Refais la lecture sans inversion : l’atelier ne le convertit pas à ta place."
        }
    }
}

/// A full 512 KB reading of the flash. Only this module can change a copy.
public struct Firmware: Hashable, Sendable {
    public static let size = 0x80000
    static let filler: UInt8 = 0xC3

    public private(set) var bytes: [UInt8]

    public init(_ data: Data) throws(FirmwareError) {
        if data.isEmpty { throw .empty }
        guard data.count == Self.size else { throw .wrongSize(data.count) }
        let bytes = [UInt8](data)
        // Under 4 KB of real content cannot be a program.
        let content = bytes.withUnsafeBufferPointer { buffer in
            buffer.reduce(into: 0) { count, byte in if byte != 0xC3 && byte != 0xFF && byte != 0 { count += 1 } }
        }
        if content < 4_096 { throw .blank }
        self.init(bytes: bytes)
        if isSwapped { throw .swapped }
    }

    init(bytes: [UInt8]) { self.bytes = bytes }

    public var data: Data { Data(bytes) }
    /// Lowercase hexadecimal.
    public var sha256: String { Self.hash(data) }

    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Little-endian word. The address must be inside the file.
    public func word(_ address: Int) -> UInt16 {
        UInt16(bytes[address]) | UInt16(bytes[address + 1]) << 8
    }
    public func signed(_ address: Int) -> Int16 { Int16(bitPattern: word(address)) }
    func long(_ address: Int) -> UInt32 { UInt32(word(address)) | UInt32(word(address + 2)) << 16 }

    mutating func write(_ value: Int16, at address: Int) {
        let word = UInt16(bitPattern: value)
        bytes[address] = UInt8(truncatingIfNeeded: word)
        bytes[address + 1] = UInt8(truncatingIfNeeded: word >> 8)
    }
    mutating func write(long value: UInt32, at address: Int) {
        write(Int16(truncatingIfNeeded: value), at: address)
        write(Int16(truncatingIfNeeded: value >> 16), at: address + 2)
    }
    mutating func replace(_ content: [UInt8], at address: Int) {
        bytes.replaceSubrange(address..<address + content.count, with: content)
    }

    func isBlank(_ range: Range<Int>) -> Bool { bytes[range].allSatisfy { $0 == Self.filler } }

    /// Every position of a byte pattern. Nil matches anything.
    func positions(of pattern: [UInt8?], in range: Range<Int>) -> [Int] {
        guard range.count >= pattern.count, let first = pattern.first ?? nil else { return [] }
        return bytes.withUnsafeBufferPointer { buffer in
            var found: [Int] = []
            for position in range.lowerBound...(range.upperBound - pattern.count) where buffer[position] == first {
                if pattern.indices.allSatisfy({ pattern[$0] == nil || pattern[$0] == buffer[position + $0] }) {
                    found.append(position)
                }
            }
            return found
        }
    }
    func positions(of text: String, in range: Range<Int> = 0..<Firmware.size) -> [Int] {
        positions(of: text.utf8.map(Optional.some), in: range)
    }

    /// Printable ASCII, or nil when the bytes are not text.
    func text(at address: Int, count: Int) -> String? {
        guard address >= 0, address + count <= bytes.count else { return nil }
        let slice = bytes[address..<address + count]
        guard slice.allSatisfy({ (0x20...0x7E).contains($0) }) else { return nil }
        return String(decoding: slice, as: UTF8.self).trimmingCharacters(in: .whitespaces)
    }

    /// Addresses of the bytes that differ, grouped when they touch.
    public func differences(with other: Firmware) -> [Range<Int>] {
        var ranges: [Range<Int>] = []
        bytes.withUnsafeBufferPointer { left in
            other.bytes.withUnsafeBufferPointer { right in
                for index in 0..<min(left.count, right.count) where left[index] != right[index] {
                    if let last = ranges.last, last.upperBound == index {
                        ranges[ranges.count - 1] = last.lowerBound..<index + 1
                    } else {
                        ranges.append(index..<index + 1)
                    }
                }
            }
        }
        return ranges
    }

    private static let signatures = [0x50008, 0x58008, 0x60008, 0x64008, 0x70008]

    /// True when the known markings appear only after swapping each pair of bytes.
    private var isSwapped: Bool {
        let marked = Self.signatures.contains { text(at: $0, count: 4) == "V4.1" }
        if marked || !positions(of: "EDC  ").isEmpty { return false }
        var swapped = bytes
        swapped.withUnsafeMutableBufferPointer { buffer in
            for index in stride(from: 0, to: buffer.count, by: 2) { buffer.swapAt(index, index + 1) }
        }
        let other = Firmware(bytes: swapped)
        return Self.signatures.contains { other.text(at: $0, count: 4) == "V4.1" }
            || !other.positions(of: "EDC  ").isEmpty
    }
}
