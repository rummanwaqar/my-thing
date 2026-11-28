import Foundation
import MyThingLinkKit

/// EventKit + the user's selection → the snapshot the device gets.
@MainActor
struct CalendarFeed {
    let eventKit: EventKitCalendar
    let settings: AppSettings

    func snapshot(now: Date = .now) -> CalendarSnapshot {
        let calendar = Calendar.current
        let window = SnapshotBuilder.window(now: now, calendar: calendar)
        let events = eventKit.events(in: window, calendarIDs: settings.selectedCalendarIDs)
        return SnapshotBuilder.build(events: events, now: now, calendar: calendar)
    }
}
