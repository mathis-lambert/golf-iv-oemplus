import Foundation

/// Generic diagnosis on the K-line, once the engine is awake. ISO 9141-2, or KWP2000 on later engines.
public final class OBDLine {
    private let port: any KLineBytes
    private let modern: Bool
    private var responder: UInt8?

    public init(_ port: any KLineBytes, kind: KLineProtocol) throws {
        guard kind != .keyword1281 else { throw LinkError.unsupported }
        self.port = port
        modern = kind == .keyword2000
    }

    /// Bytes after the service in the answer, when they are known. Spares the silence that ends the others.
    private static func size(_ request: [UInt8]) -> Int? {
        guard request.count == 2, request[0] == 1 else { return nil }
        if [0, 0x20, 0x40, 1].contains(request[1]) { return 5 }
        return OBDParameter(rawValue: request[1]).map { $0.length + 1 }
    }

    public func ask(_ request: [UInt8]) throws -> [[UInt8]] {
        guard (1...7).contains(request.count) else { throw LinkError.malformed }
        try Task.checkCancellation()
        let head: [UInt8] = modern ? [0xC0 | UInt8(request.count), KLine.obd, 0xF1] : [0x68, 0x6A, 0xF1]
        // The gearbox may have answered the last request too: its message is thrown away.
        port.discard()
        do {
            try port.transmit(head + request + [(head + request).reduce(0, &+)], gap: KLineTiming.requestByte)
            var found = [[UInt8]]()
            let size = Self.size(request)
            repeat {
                do {
                    guard let payload = try message(request[0], size: size) else { break }
                    found.append(payload)
                } catch LinkError.timeout where !found.isEmpty { break }
            } while size == nil
            return found
        } catch let error as LinkError where [.timeout, .malformed, .echo].contains(error) {
            port.discard()
            throw error
        }
    }

    private func message(_ service: UInt8, size: Int?) throws -> [UInt8]? {
        var bytes = [try port.byte(timeout: KLineTiming.response)]
        func next() throws { bytes.append(try port.byte(timeout: KLineTiming.responseByte)) }
        for _ in 0..<3 { try next() }
        let payload: [UInt8]
        if modern {
            guard bytes[0] & 0xC0 != 0, bytes[1] == 0xF1 else { throw LinkError.malformed }
            let count = Int(bytes[0] & 63)
            guard count > 0 else { throw LinkError.malformed }
            while bytes.count < count + 4 { try next() }
            payload = Array(bytes[3...].dropLast())
        } else {
            guard bytes.starts(with: [0x48, 0x6B]) else { throw LinkError.malformed }
            if let size { while bytes.count < size + 5 { try next() } } else {
                // Eleven bytes at most. A shorter message ends with a silence, before P2 starts the next one.
                while bytes.count < 11 { do { try next() } catch LinkError.timeout { break } }
            }
            payload = Array(bytes[3...].dropLast())
        }
        guard !payload.isEmpty, bytes.dropLast().reduce(0, &+) == bytes.last else { throw LinkError.malformed }
        // The gearbox may answer to the same call. Only the first control unit heard is followed.
        guard responder == nil || responder == bytes[2] else { throw LinkError.sequence }
        responder = bytes[2]
        if payload[0] == 0x7F { throw LinkError.refused }
        guard payload[0] == service | 0x40 else { throw LinkError.unsupported }
        return payload
    }
}
