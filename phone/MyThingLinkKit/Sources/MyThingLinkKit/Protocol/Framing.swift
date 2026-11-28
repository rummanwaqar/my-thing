import Foundation

// Frame = one characteristic value:
//   [type u8][seq u8][total_len u16 LE][payload chunk…]
// Every chunk repeats the header. `total_len` is the whole payload's length.
// A sender never interleaves two messages; BLE keeps writes/notifies in order.

public enum Framing {
    public static let headerSize = 4
    public static let maxPayload = Int(UInt16.max)
    /// Largest attribute value BLE allows.
    public static let maxAttributeValue = 512

    /// Splits `payload` into chunks no longer than `maxValue` bytes (the characteristic
    /// value size: ATT MTU − 3, which CoreBluetooth reports as `maximumWriteValueLength`).
    public static func chunks(type: UInt8, seq: UInt8, payload: Data, maxValue: Int) throws(ProtocolError) -> [Data] {
        guard maxValue > headerSize else { throw .invalidMaxValue(maxValue) }
        guard payload.count <= maxPayload else { throw .payloadTooLarge(payload.count) }
        let step = min(maxValue, maxAttributeValue) - headerSize
        let len = UInt16(payload.count)
        let header = Data([type, seq, UInt8(len & 0xFF), UInt8(len >> 8)])

        if payload.isEmpty { return [header] }
        let bytes = Data(payload) // zero-based indices
        return stride(from: 0, to: bytes.count, by: step).map { offset in
            header + bytes[offset..<min(offset + step, bytes.count)]
        }
    }
}

/// A complete, not yet decoded message.
public struct RawMessage: Equatable, Sendable {
    public var type: UInt8
    public var seq: UInt8
    public var payload: Data
}

/// Chunks → messages. A chunk whose (type, seq, total_len) differs from the message in
/// progress drops that message and starts a new one.
public struct Reassembler: Sendable {
    private var current: (type: UInt8, seq: UInt8, totalLen: Int, payload: Data)?

    public init() {}

    /// Returns the message when its last chunk arrives, nil while more are expected.
    /// On error the message in progress is dropped.
    public mutating func push(_ chunk: Data) throws(ProtocolError) -> RawMessage? {
        let bytes = [UInt8](chunk)
        guard bytes.count >= Framing.headerSize else {
            current = nil
            throw .chunkTooShort(bytes.count)
        }
        let type = bytes[0], seq = bytes[1]
        let totalLen = Int(bytes[2]) | Int(bytes[3]) << 8
        let body = Data(bytes[Framing.headerSize...])

        if let c = current, c.type == type, c.seq == seq, c.totalLen == totalLen {
            current!.payload.append(body)
        } else {
            current = (type, seq, totalLen, body)
        }

        let received = current!.payload.count
        if received > totalLen {
            current = nil
            throw .chunkOverflow(totalLen: totalLen, received: received)
        }
        guard received == totalLen else { return nil }
        let done = RawMessage(type: type, seq: seq, payload: current!.payload)
        current = nil
        return done
    }
}

/// Message → chunks, with a per-sender seq that wraps at 255.
public struct MessageSender: Sendable {
    public private(set) var nextSeq: UInt8

    public init(firstSeq: UInt8 = 0) { nextSeq = firstSeq }

    public mutating func encode(_ message: Message, maxValue: Int) throws -> (seq: UInt8, chunks: [Data]) {
        let seq = nextSeq
        let chunks = try Framing.chunks(type: message.typeCode, seq: seq, payload: try Codec.encode(message), maxValue: maxValue)
        nextSeq &+= 1
        return (seq, chunks)
    }
}

/// Chunks → decoded messages or errors to report.
public struct MessageReceiver: Sendable {
    public enum Output: Equatable, Sendable {
        case message(seq: UInt8, Message)
        /// `seq` is nil when the chunk was too short to have a header.
        case failed(seq: UInt8?, ProtocolError)
    }

    private var reassembler = Reassembler()

    public init() {}

    /// nil while a message is still incomplete.
    public mutating func push(_ chunk: Data) -> Output? {
        let raw: RawMessage
        do {
            guard let r = try reassembler.push(chunk) else { return nil }
            raw = r
        } catch {
            return .failed(seq: chunk.count >= 2 ? [UInt8](chunk)[1] : nil, error)
        }
        do {
            return .message(seq: raw.seq, try Codec.decode(type: raw.type, payload: raw.payload))
        } catch {
            return .failed(seq: raw.seq, error)
        }
    }
}
