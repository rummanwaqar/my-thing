import Foundation

/// One line of the debug frame log.
public struct FrameLogEntry: Identifiable, Sendable {
    public enum Kind: Sendable { case sent, received, problem, info }

    public let id: Int
    public let time: Date
    public let kind: Kind
    /// Message type code; nil for notes and unreadable chunks.
    public let type: UInt8?
    public let seq: UInt8?
    /// Payload bytes and the number of chunks they travelled in.
    public let bytes: Int
    public let chunks: Int
    public let payload: Data
    public let note: String?

    public var title: String {
        switch kind {
        case .sent, .received: type.map(MessageType.name(for:)) ?? "?"
        case .problem, .info: note ?? ""
        }
    }

    /// Payload pretty-printed if it is JSON, else as text.
    public var prettyPayload: String {
        guard !payload.isEmpty else { return "" }
        if let object = try? JSONSerialization.jsonObject(with: payload),
           let data = try? JSONSerialization.data(withJSONObject: object,
                                                  options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) {
            return String(decoding: data, as: UTF8.self)
        }
        return String(decoding: payload, as: UTF8.self)
    }
}

extension MessageType {
    public var name: String {
        switch self {
        case .hello: "Hello"
        case .syncRequest: "SyncRequest"
        case .pomodoro: "Pomodoro"
        case .time: "Time"
        case .calendar: "Calendar"
        case .config: "Config"
        case .ack: "Ack"
        case .error: "Error"
        }
    }

    public static func name(for code: UInt8) -> String {
        MessageType(rawValue: code)?.name ?? String(format: "Unknown 0x%02x", code)
    }
}
