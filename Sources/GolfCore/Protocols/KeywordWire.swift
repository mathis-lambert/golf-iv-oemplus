import Foundation

/// KW1281 blocks. Every byte except the last is acknowledged by its complement.
public final class KeywordWire: BlockLink {
    let port: any KLineBytes
    private var started = false
    public init(_ port: any KLineBytes) { self.port = port }

    public func receive() throws -> Block {
        var size = try port.byte(timeout: 1000)
        // A control unit that missed the key complement sends its synchronisation again.
        for _ in 0..<5 where !started && size == 0x55 {
            guard try KLine.greet(port, address: 0) == .keyword1281 else { throw LinkError.sequence }
            size = try port.byte(timeout: 1000)
        }
        started = true
        guard size >= 3 else { throw LinkError.malformed }
        var bytes = [size]
        for _ in 0..<Int(size) {
            port.spacing(KLineTiming.blockByte)
            try port.transmit(~bytes[bytes.count - 1])
            bytes.append(try port.byte(timeout: 350))
        }
        return try Block.parse(bytes)
    }

    public func send(_ block: Block) throws {
        guard BlockTitle.requests[block.title] == block.data.count else { throw LinkError.unsupported }
        let bytes = try block.encoded()
        port.spacing(KLineTiming.block)
        for (index, b) in bytes.enumerated() {
            try port.transmit(b)
            if index < bytes.count - 1 {
                guard try port.byte(timeout: 350) == ~b else { throw LinkError.sequence }
                port.spacing(KLineTiming.blockByte)
            }
        }
    }
}
