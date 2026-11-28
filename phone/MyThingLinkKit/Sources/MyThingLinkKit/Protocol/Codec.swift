import Foundation
import CryptoKit

public enum ProtocolError: Error, Equatable, Sendable {
    /// Chunk shorter than the 4-byte header.
    case chunkTooShort(Int)
    /// Chunk would take the message past its `total_len`.
    case chunkOverflow(totalLen: Int, received: Int)
    case payloadTooLarge(Int)
    /// Characteristic value size too small to carry a header and one byte.
    case invalidMaxValue(Int)
    case badJSON(type: UInt8, detail: String)

    /// Sent in `ErrorReport.code`.
    public var code: String {
        switch self {
        case .chunkTooShort, .chunkOverflow: "bad_frame"
        case .payloadTooLarge, .invalidMaxValue: "too_large"
        case .badJSON: "bad_json"
        }
    }
}

/// Message ↔ JSON payload. Output is deterministic (sorted keys) so example frames are stable.
public enum Codec {
    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    public static func encode(_ message: Message) throws -> Data {
        let encoder = makeEncoder()
        switch message {
        case .hello(let m): return try encoder.encode(m)
        case .syncRequest(let m): return try encoder.encode(m)
        case .pomodoro(let m): return try encoder.encode(m)
        case .time(let m): return try encoder.encode(m)
        case .calendar(let m): return try encoder.encode(m)
        case .config(let m): return try encoder.encode(m)
        case .ack(let m): return try encoder.encode(m)
        case .error(let m): return try encoder.encode(m)
        case .unknown(_, let payload): return payload
        }
    }

    public static func decode(type: UInt8, payload: Data) throws(ProtocolError) -> Message {
        guard let known = MessageType(rawValue: type) else { return .unknown(type: type, payload: payload) }
        do {
            let d = JSONDecoder()
            switch known {
            case .hello: return .hello(try d.decode(Hello.self, from: payload))
            case .syncRequest: return .syncRequest(try d.decode(SyncRequest.self, from: payload))
            case .pomodoro: return .pomodoro(try d.decode(PomodoroUpdate.self, from: payload))
            case .time: return .time(try d.decode(TimeSync.self, from: payload))
            case .calendar: return .calendar(try d.decode(CalendarSnapshot.self, from: payload))
            case .config: return .config(try d.decode(ConfigUpdate.self, from: payload))
            case .ack: return .ack(try d.decode(Ack.self, from: payload))
            case .error: return .error(try d.decode(ErrorReport.self, from: payload))
            }
        } catch {
            throw .badJSON(type: type, detail: String(describing: error))
        }
    }
}

/// Content hashes are computed only on the phone and sent alongside the content;
/// the device stores and echoes them, never recomputes. 16 hex chars.
public enum ContentHash {
    public static func of<T: Encodable>(_ value: T) -> String {
        // Encoding plain structs of strings, ints and bools cannot fail.
        guard let data = try? Codec.makeEncoder().encode(value) else {
            preconditionFailure("unencodable hash content: \(T.self)")
        }
        return SHA256.hash(data: data).prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}
