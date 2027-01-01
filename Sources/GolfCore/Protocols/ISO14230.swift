import Foundation

/// ISO 14230-2, physical addressing. Long responses carry their length in a separate byte.
public struct KWPFrame: Equatable, Sendable {
    public let target: UInt8
    public let source: UInt8
    public let payload: [UInt8]

    public init(_ target: UInt8, _ source: UInt8, _ payload: [UInt8]) {
        self.target = target
        self.source = source
        self.payload = payload
    }
    public func encoded() throws -> [UInt8] {
        guard (1...63).contains(payload.count) else { throw LinkError.malformed }
        let bytes = [0x80 | UInt8(payload.count), target, source] + payload
        return bytes + [bytes.reduce(0, &+)]
    }
    public static func parse(_ bytes: [UInt8]) throws -> KWPFrame {
        guard bytes.count >= 5, bytes[0] & 0xC0 == 0x80,
            bytes.dropLast().reduce(0, &+) == bytes.last
        else { throw LinkError.malformed }
        let short = Int(bytes[0] & 63)
        let header = short == 0 ? 4 : 3
        guard bytes.count == header + (short == 0 ? Int(bytes[3]) : short) + 1, bytes.count > header + 1
        else { throw LinkError.malformed }
        return KWPFrame(bytes[1], bytes[2], Array(bytes[header...].dropLast()))
    }
}
