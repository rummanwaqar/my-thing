import Foundation

/// A calendar as the phone lists it, for choosing which to include.
public struct CalendarInfo: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    /// "#rrggbb".
    public var color: String
    /// Account it belongs to ("Gmail", "iCloud", …), for grouping.
    public var source: String

    public init(id: String, title: String, color: String, source: String) {
        self.id = id
        self.title = title
        self.color = color
        self.source = source
    }
}

/// One occurrence as read from the platform calendar (EventKit), before it becomes a
/// wire `CalendarEvent`. Plain values so the rules here are testable without EventKit.
public struct SourceEvent: Equatable, Sendable {
    public enum Organizer: Sendable { case me, someoneElse, none }
    /// My response when I'm an attendee. Tentative and no-reply count as pending.
    public enum Response: Sendable { case accepted, declined, pending }

    /// Same for every occurrence of a recurring event.
    public var identifier: String
    public var title: String
    public var start: Date
    public var end: Date
    public var allDay: Bool
    public var calendarTitle: String
    public var calendarColor: String
    /// False for subscribed / read-only calendars (holidays, birthdays).
    public var calendarWritable: Bool
    public var location: String?
    public var organizer: Organizer
    /// nil when I'm not on the attendee list.
    public var myResponse: Response?
    public var cancelled: Bool

    public init(identifier: String, title: String, start: Date, end: Date, allDay: Bool = false,
                calendarTitle: String, calendarColor: String, calendarWritable: Bool = true,
                location: String? = nil, organizer: Organizer = .none, myResponse: Response? = nil,
                cancelled: Bool = false) {
        self.identifier = identifier
        self.title = title
        self.start = start
        self.end = end
        self.allDay = allDay
        self.calendarTitle = calendarTitle
        self.calendarColor = calendarColor
        self.calendarWritable = calendarWritable
        self.location = location
        self.organizer = organizer
        self.myResponse = myResponse
        self.cancelled = cancelled
    }
}

/// Platform events → the `Calendar` message. Same rules as the device's Google code
/// (`src/google/calendar.rs`), so the board looks the same with either source.
public enum SnapshotBuilder {
    public static let windowDays = 7

    /// Start of today (local) to the same time `windowDays` later.
    public static func window(now: Date, calendar: Calendar) -> DateInterval {
        let start = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: windowDays, to: start)!
        return DateInterval(start: start, end: end)
    }

    /// Badge, in the device's order: focus, booked, pending, other.
    public static func kind(of e: SourceEvent) -> EventKind {
        // Google's "focus time" type doesn't survive into EventKit; go by its default title.
        let title = e.title.trimmingCharacters(in: .whitespaces).lowercased()
        if title == "focus" || title.hasPrefix("focus time") { return .focus }
        // Google marks my own events (no guests) as organized by me; EventKit leaves
        // the organizer empty for those, so count them unless the calendar is read-only.
        if e.organizer == .me || (e.organizer == .none && e.myResponse == nil && e.calendarWritable) { return .booked }
        if let r = e.myResponse, r != .accepted { return .pending }
        return .other
    }

    /// `calendar` supplies the time zone for all-day boundaries and the window.
    public static func build(events: [SourceEvent], now: Date, calendar: Calendar) -> CalendarSnapshot {
        let window = window(now: now, calendar: calendar)
        let wire = events
            .filter { !$0.cancelled && $0.myResponse != .declined }
            .map { wireEvent($0, calendar: calendar) }
            .filter { $0.end > epoch(window.start) && $0.start < epoch(window.end) }
            .sorted(by: order)
        return CalendarSnapshot(generatedAt: epoch(now), windowStart: epoch(window.start),
                                windowEnd: epoch(window.end), events: wire)
    }

    static func wireEvent(_ e: SourceEvent, calendar: Calendar) -> CalendarEvent {
        var start = e.start, end = e.end
        if e.allDay {
            // EventKit ends all-day events at 23:59:59 of the last day; the wire wants the
            // exclusive midnight after it. Accept either form.
            start = calendar.startOfDay(for: e.start)
            let lastDay = calendar.startOfDay(for: max(e.start, e.end.addingTimeInterval(-1)))
            end = calendar.date(byAdding: .day, value: 1, to: lastDay)!
        }
        let location = e.location?.trimmingCharacters(in: .whitespacesAndNewlines)
        return CalendarEvent(id: "\(e.identifier)@\(epoch(e.start))", title: e.title,
                             start: epoch(start), end: epoch(end), allDay: e.allDay,
                             calendar: e.calendarTitle, color: e.calendarColor,
                             location: location?.isEmpty == false ? location : nil, kind: kind(of: e))
    }

    /// Start; all-day first at the same start; title; then id so the hash is stable.
    static func order(_ a: CalendarEvent, _ b: CalendarEvent) -> Bool {
        if a.start != b.start { return a.start < b.start }
        if a.allDay != b.allDay { return a.allDay }
        if a.title != b.title { return a.title < b.title }
        return a.id < b.id
    }

    static func epoch(_ d: Date) -> Int64 { Int64(d.timeIntervalSince1970.rounded(.down)) }
}
