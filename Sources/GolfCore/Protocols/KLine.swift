import Foundation

/// Half-duplex K-line. The cable returns an echo of every byte it sends.
public protocol KLineBytes: AnyObject {
    func byte(timeout: Int32) throws -> UInt8
    func transmit(_ value: UInt8) throws
    /// Sends a whole request with `gap` µs between bytes, then checks its echo.
    func transmit(_ frame: [UInt8], gap: UInt32) throws
    func spacing(_ microseconds: UInt32)
    /// Drops whatever is pending, before a request is repeated.
    func discard()
}

/// A line that can also wake a control unit.
public protocol KLinePort: KLineBytes {
    /// Sends `address` at 5 baud, then returns the first byte received at `baud`.
    func wake(_ address: UInt8, baud: Int) throws -> UInt8
}

/// ISO 14230-2 limits, shared with ISO 9141-2. Delays in µs, timeouts in ms.
/// Each timeout is the standard maximum plus the 16 ms an FTDI chip may hold a byte back.
public enum KLineTiming {
    /// W4, 25 to 50 ms between the second key byte and its complement.
    public static let keyComplement: UInt32 = 25_000
    /// W5, 300 ms of silence before the address byte.
    public static let idle: UInt32 = 300_000
    /// P3, 55 ms to 5 s between a response and the next request.
    public static let request: UInt32 = 55_000
    /// P4, 5 to 20 ms between two bytes of a request.
    public static let requestByte: UInt32 = 5_000
    /// Longest P3. After that a control unit has closed the session.
    public static let expiry: UInt32 = 5_000_000
    /// W1, 60 to 300 ms from the address to the synchronisation byte.
    public static let sync: Int32 = 350
    /// W2, W3 and W4, 50 ms at most.
    public static let key: Int32 = 100
    /// P2, 50 ms at most, for the first byte of a response.
    public static let response: Int32 = 150
    /// P1, 20 ms at most between two bytes of a response.
    public static let responseByte: Int32 = 65
    /// KW1281 has no published limits. Values in common use, SAE J2818 allows 1 to 50 ms per byte.
    public static let blockByte: UInt32 = 2_000
    public static let block: UInt32 = 25_000
}

public enum KLineProtocol: Equatable, Sendable {
    case keyword1281, iso9141, keyword2000

    public var title: String {
        switch self {
        case .keyword1281: "KW1281"
        case .keyword2000: "KWP2000"
        case .iso9141: "ISO 9141-2"
        }
    }

    /// Key bytes carry seven data bits each, low part first.
    public init?(_ first: UInt8, _ second: UInt8) {
        if first == second, first == 0x08 || first == 0x94 {
            self = .iso9141
            return
        }
        switch Int(second & 127) << 7 + Int(first & 127) {
        case 1281: self = .keyword1281
        case 2000...2047: self = .keyword2000
        default: return nil
        }
    }
}

public enum KLine {
    public static let rates = [10_400, 9_600, 4_800]
    /// Functional address of generic OBD.
    public static let obd: UInt8 = 0x33

    /// Volkswagen addresses have seven bits and odd parity.
    public static func oddParity(_ address: UInt8) -> UInt8 {
        let data = address & 127
        return data.nonzeroBitCount.isMultiple(of: 2) ? data | 128 : data
    }

    /// Start bit, eight data bits with the lowest first, stop bit.
    public static func bits(_ byte: UInt8) -> [Bool] {
        [false] + (0..<8).map { byte & (1 << $0) != 0 } + [true]
    }

    /// Wakes a control unit and finds its speed and protocol.
    /// A garbled synchronisation byte moves on to the next speed. Silence allows one more try.
    public static func open(
        _ port: any KLinePort, address: UInt8, rates: [Int]
    ) throws -> (kind: KLineProtocol, baud: Int) {
        var candidates = rates[...]
        var silent = false
        while let baud = candidates.first {
            try Task.checkCancellation()
            do {
                guard try port.wake(address, baud: baud) == 0x55 else { throw LinkError.speed }
                return (try greet(port, address: address), baud)
            } catch LinkError.speed {
                candidates.removeFirst()
            } catch LinkError.timeout {
                if silent { throw LinkError.silent }
                silent = true
            }
            port.spacing(1_000_000)
        }
        throw LinkError.speed
    }

    /// Key bytes and their complement, once the synchronisation byte is read.
    static func greet(_ port: any KLineBytes, address: UInt8) throws -> KLineProtocol {
        let first = try port.byte(timeout: KLineTiming.key)
        let second = try port.byte(timeout: KLineTiming.key)
        guard let kind = KLineProtocol(first, second) else { throw LinkError.unsupported }
        port.spacing(KLineTiming.keyComplement)
        try port.transmit(~second)
        if kind != .keyword1281 {
            guard try port.byte(timeout: KLineTiming.key) == ~address else { throw LinkError.sequence }
        }
        return kind
    }
}
