import EventKit
import UIKit
import MyThingLinkKit

/// Reads every calendar added in iOS Settings (Google, iCloud, Exchange) through EventKit.
@MainActor @Observable
final class EventKitCalendar {
    enum Access { case notDetermined, granted, denied }

    private(set) var access: Access = .notDetermined
    /// All event calendars, sorted by account then title.
    private(set) var calendars: [CalendarInfo] = []
    /// Called when anything in the calendar database changes.
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private var observer: NSObjectProtocol?

    init() {
        refreshAccess()
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reload()
                self?.onChange?()
            }
        }
        reload()
    }

    func requestAccess() async {
        _ = try? await store.requestFullAccessToEvents()
        refreshAccess()
        reload()
        onChange?()
    }

    /// Events in `interval` on the given calendars (nil: all). Empty without access.
    func events(in interval: DateInterval, calendarIDs: Set<String>?) -> [SourceEvent] {
        guard access == .granted else { return [] }
        let ekCalendars = store.calendars(for: .event).filter { calendarIDs?.contains($0.calendarIdentifier) ?? true }
        guard !ekCalendars.isEmpty else { return [] }
        let predicate = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: ekCalendars)
        return store.events(matching: predicate).map(Self.sourceEvent)
    }

    /// Re-reads access and calendars (the user may have changed them in iOS Settings).
    func refresh() {
        let before = access
        refreshAccess()
        reload()
        if access != before { onChange?() }
    }

    // MARK: private

    private func refreshAccess() {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: access = .granted
        case .notDetermined: access = .notDetermined
        default: access = .denied // denied, restricted, write-only
        }
    }

    private func reload() {
        guard access == .granted else { calendars = []; return }
        calendars = store.calendars(for: .event)
            .map { CalendarInfo(id: $0.calendarIdentifier, title: $0.title,
                                color: Self.hex($0.cgColor), source: $0.source?.title ?? "Other") }
            .sorted { ($0.source, $0.title) < ($1.source, $1.title) }
    }

    private static func sourceEvent(_ e: EKEvent) -> SourceEvent {
        let organizer: SourceEvent.Organizer = switch e.organizer?.isCurrentUser {
        case true?: .me
        case false?: .someoneElse
        case nil: .none
        }
        let response: SourceEvent.Response? = e.attendees?.first(where: \.isCurrentUser).map {
            switch $0.participantStatus {
            case .accepted: .accepted
            case .declined: .declined
            default: .pending // pending, tentative, unknown, delegated…
            }
        }
        return SourceEvent(
            identifier: e.eventIdentifier ?? e.calendarItemIdentifier,
            title: e.title ?? "",
            start: e.startDate,
            end: e.endDate,
            allDay: e.isAllDay,
            calendarTitle: e.calendar?.title ?? "",
            calendarColor: hex(e.calendar?.cgColor),
            calendarWritable: e.calendar?.allowsContentModifications ?? false,
            location: e.location,
            organizer: organizer,
            myResponse: response,
            cancelled: e.status == .canceled)
    }

    private static func hex(_ color: CGColor?) -> String {
        guard let color else { return "#888888" }
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(cgColor: color).getRed(&r, green: &g, blue: &b, alpha: &a)
        let byte = { (v: CGFloat) in Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(r), byte(g), byte(b))
    }
}
