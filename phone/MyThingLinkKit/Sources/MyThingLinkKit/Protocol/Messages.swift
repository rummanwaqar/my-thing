import Foundation

// Message bodies. JSON keys are snake_case via explicit CodingKeys; times are UTC
// epoch seconds. Decoding ignores unknown keys, and string "enums" are open
// (unknown values decode and round-trip) so either side can be updated first.

/// Type byte of every frame. Unknown codes are reassembled and then ignored.
public enum MessageType: UInt8, CaseIterable, Sendable {
    // device → phone
    case hello = 0x01
    case syncRequest = 0x02
    case pomodoro = 0x03
    // phone → device
    case time = 0x10
    case calendar = 0x11
    case config = 0x12
    // both
    case ack = 0x7E
    case error = 0x7F
}

public enum Message: Equatable, Sendable {
    case hello(Hello)
    case syncRequest(SyncRequest)
    case pomodoro(PomodoroUpdate)
    case time(TimeSync)
    case calendar(CalendarSnapshot)
    case config(ConfigUpdate)
    case ack(Ack)
    case error(ErrorReport)
    /// A type code this build doesn't know. Payload kept as received.
    case unknown(type: UInt8, payload: Data)

    public var typeCode: UInt8 {
        switch self {
        case .hello: MessageType.hello.rawValue
        case .syncRequest: MessageType.syncRequest.rawValue
        case .pomodoro: MessageType.pomodoro.rawValue
        case .time: MessageType.time.rawValue
        case .calendar: MessageType.calendar.rawValue
        case .config: MessageType.config.rawValue
        case .ack: MessageType.ack.rawValue
        case .error: MessageType.error.rawValue
        case .unknown(let type, _): type
        }
    }
}

// MARK: device → phone

public struct Hello: Codable, Equatable, Sendable {
    public var protocolVersion: Int
    public var firmware: String
    /// Hash of the last `Config` the device stored, as the phone sent it.
    public var configHash: String?
    /// Hash of the last `Calendar` the device stored, as the phone sent it.
    public var calendarHash: String?
    /// When the device last got a `Time` (nil: none since boot).
    public var lastTimeSync: Int64?

    public init(protocolVersion: Int = MyThingLinkKit.protocolVersion, firmware: String,
                configHash: String? = nil, calendarHash: String? = nil, lastTimeSync: Int64? = nil) {
        self.protocolVersion = protocolVersion
        self.firmware = firmware
        self.configHash = configHash
        self.calendarHash = calendarHash
        self.lastTimeSync = lastTimeSync
    }

    enum CodingKeys: String, CodingKey {
        case protocolVersion = "protocol", firmware
        case configHash = "config_hash", calendarHash = "calendar_hash", lastTimeSync = "last_time_sync"
    }
}

public struct SyncItem: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let time = SyncItem(rawValue: "time")
    public static let calendar = SyncItem(rawValue: "calendar")
    public static let config = SyncItem(rawValue: "config")
}

public struct SyncRequest: Codable, Equatable, Sendable {
    public var want: [SyncItem]
    public init(want: [SyncItem]) { self.want = want }
}

public struct PomodoroEvent: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let started = PomodoroEvent(rawValue: "started")
    public static let paused = PomodoroEvent(rawValue: "paused")
    public static let cancelled = PomodoroEvent(rawValue: "cancelled")
    public static let finished = PomodoroEvent(rawValue: "finished")
    public static let breakStarted = PomodoroEvent(rawValue: "break_started")
}

public struct PomodoroPhase: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let focus = PomodoroPhase(rawValue: "focus")
    public static let `break` = PomodoroPhase(rawValue: "break")
}

/// `started` and `break_started` carry `ends_at`, or `remaining_s` when the device
/// has had no `Time` since boot. A resume after pause is another `started`.
public struct PomodoroUpdate: Codable, Equatable, Sendable {
    public var event: PomodoroEvent
    public var phase: PomodoroPhase?
    public var endsAt: Int64?
    public var remainingS: Int?

    public init(event: PomodoroEvent, phase: PomodoroPhase? = nil, endsAt: Int64? = nil, remainingS: Int? = nil) {
        self.event = event
        self.phase = phase
        self.endsAt = endsAt
        self.remainingS = remainingS
    }

    enum CodingKeys: String, CodingKey {
        case event, phase, endsAt = "ends_at", remainingS = "remaining_s"
    }
}

// MARK: phone → device

public struct TimeSync: Codable, Equatable, Sendable {
    public var utc: Int64
    /// Current offset from UTC, seconds east.
    public var offsetS: Int
    /// IANA name, e.g. "Europe/Amsterdam".
    public var zone: String
    /// Next DST transition, so the device can switch offset without the phone.
    public var nextDstChange: Int64?
    /// Offset after `nextDstChange`.
    public var nextOffsetS: Int?

    public init(utc: Int64, offsetS: Int, zone: String, nextDstChange: Int64? = nil, nextOffsetS: Int? = nil) {
        self.utc = utc
        self.offsetS = offsetS
        self.zone = zone
        self.nextDstChange = nextDstChange
        self.nextOffsetS = nextOffsetS
    }

    enum CodingKeys: String, CodingKey {
        case utc, offsetS = "offset_s", zone, nextDstChange = "next_dst_change", nextOffsetS = "next_offset_s"
    }
}

/// Badge on the device (`calendar::Kind`).
public struct EventKind: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let focus = EventKind(rawValue: "focus")
    public static let booked = EventKind(rawValue: "booked")
    public static let pending = EventKind(rawValue: "pending")
    public static let other = EventKind(rawValue: "other")
}

public struct CalendarEvent: Codable, Equatable, Sendable {
    /// Unique per occurrence: EventKit identifier + "@" + start.
    public var id: String
    public var title: String
    public var start: Int64
    /// Exclusive. All-day events: local midnight after the last day.
    public var end: Int64
    public var allDay: Bool
    /// Calendar name.
    public var calendar: String
    /// "#rrggbb".
    public var color: String
    /// Raw; the device tidies room names.
    public var location: String?
    public var kind: EventKind

    public init(id: String, title: String, start: Int64, end: Int64, allDay: Bool,
                calendar: String, color: String, location: String? = nil, kind: EventKind) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.allDay = allDay
        self.calendar = calendar
        self.color = color
        self.location = location
        self.kind = kind
    }

    enum CodingKeys: String, CodingKey {
        case id, title, start, end, allDay = "all_day", calendar, color, location, kind
    }
}

/// Always a full replace. `hash` covers the window and events, not `generated_at`.
public struct CalendarSnapshot: Codable, Equatable, Sendable {
    public var hash: String
    public var generatedAt: Int64
    public var windowStart: Int64
    public var windowEnd: Int64
    public var events: [CalendarEvent]

    /// Computes `hash` from the content.
    public init(generatedAt: Int64, windowStart: Int64, windowEnd: Int64, events: [CalendarEvent]) {
        self.hash = ContentHash.of(Content(windowStart: windowStart, windowEnd: windowEnd, events: events))
        self.generatedAt = generatedAt
        self.windowStart = windowStart
        self.windowEnd = windowEnd
        self.events = events
    }

    /// True if `hash` matches the content (it was built by `init(generatedAt:…)`).
    public var hashIsValid: Bool {
        hash == ContentHash.of(Content(windowStart: windowStart, windowEnd: windowEnd, events: events))
    }

    private struct Content: Encodable {
        var windowStart: Int64
        var windowEnd: Int64
        var events: [CalendarEvent]
        enum CodingKeys: String, CodingKey { case windowStart = "window_start", windowEnd = "window_end", events }
    }

    enum CodingKeys: String, CodingKey {
        case hash, generatedAt = "generated_at", windowStart = "window_start", windowEnd = "window_end", events
    }
}

public struct PomodoroPreset: Codable, Equatable, Sendable {
    public var focusMin: Int
    public var breakMin: Int
    public init(focusMin: Int, breakMin: Int) {
        self.focusMin = focusMin
        self.breakMin = breakMin
    }
    enum CodingKeys: String, CodingKey { case focusMin = "focus_min", breakMin = "break_min" }
}

/// What the device stores. Calendar selection stays on the phone.
public struct DeviceConfig: Codable, Equatable, Sendable {
    public var presets: [PomodoroPreset]
    public var lockGraceS: Int
    /// 0...100.
    public var brightness: Int
    public var clock24h: Bool

    /// Matches the device's `pomodoro::PRESETS`.
    public static let defaults = DeviceConfig(
        presets: [.init(focusMin: 25, breakMin: 5), .init(focusMin: 50, breakMin: 10), .init(focusMin: 15, breakMin: 3)],
        lockGraceS: 60, brightness: 80, clock24h: true)

    public init(presets: [PomodoroPreset], lockGraceS: Int, brightness: Int, clock24h: Bool) {
        self.presets = presets
        self.lockGraceS = lockGraceS
        self.brightness = brightness
        self.clock24h = clock24h
    }

    enum CodingKeys: String, CodingKey {
        case presets, lockGraceS = "lock_grace_s", brightness, clock24h = "clock_24h"
    }
}

/// `hash` covers `config`.
public struct ConfigUpdate: Codable, Equatable, Sendable {
    public var hash: String
    public var config: DeviceConfig

    /// Computes `hash` from the config.
    public init(config: DeviceConfig) {
        self.hash = ContentHash.of(config)
        self.config = config
    }

    public var hashIsValid: Bool { hash == ContentHash.of(config) }
}

// MARK: both directions

public struct Ack: Codable, Equatable, Sendable {
    /// Seq of the acknowledged message.
    public var seq: UInt8
    public init(seq: UInt8) { self.seq = seq }
}

public struct ErrorReport: Codable, Equatable, Sendable {
    /// Seq of the offending message, if its header was readable.
    public var seq: UInt8?
    /// Machine-readable: see `ProtocolError.code`.
    public var code: String
    public var message: String?

    public init(seq: UInt8?, code: String, message: String? = nil) {
        self.seq = seq
        self.code = code
        self.message = message
    }
}
