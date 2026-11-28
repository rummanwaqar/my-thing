import Foundation
import Testing
@testable import MyThingLinkKit

private let amsterdam: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "Europe/Amsterdam")!
    return c
}()

/// Local Amsterdam time.
private func at(_ y: Int, _ mo: Int, _ d: Int, _ h: Int = 0, _ mi: Int = 0, _ s: Int = 0) -> Date {
    amsterdam.date(from: DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: s))!
}

private let now = at(2026, 11, 30, 10, 17)

private func ev(_ title: String = "Meeting", _ start: Date = at(2026, 11, 30, 14), _ end: Date = at(2026, 11, 30, 15),
                id: String = "E1", allDay: Bool = false, writable: Bool = true,
                organizer: SourceEvent.Organizer = .none, response: SourceEvent.Response? = nil,
                cancelled: Bool = false, location: String? = nil) -> SourceEvent {
    SourceEvent(identifier: id, title: title, start: start, end: end, allDay: allDay,
                calendarTitle: "Work", calendarColor: "#1a73e8", calendarWritable: writable,
                location: location, organizer: organizer, myResponse: response, cancelled: cancelled)
}

private func build(_ events: [SourceEvent], now: Date = now) -> CalendarSnapshot {
    SnapshotBuilder.build(events: events, now: now, calendar: amsterdam)
}

// MARK: window

@Test func windowIsStartOfTodayPlusSevenDays() {
    let w = SnapshotBuilder.window(now: now, calendar: amsterdam)
    #expect(w.start == at(2026, 11, 30))
    #expect(w.end == at(2026, 12, 7))
}

@Test func windowAcrossDSTIsSevenCalendarDays() {
    let w = SnapshotBuilder.window(now: at(2027, 3, 25, 9), calendar: amsterdam)
    #expect(w.end == at(2027, 4, 1))
    #expect(w.duration == 7 * 86_400 - 3600) // the spring-forward night is an hour short
}

@Test func hashIsStableThroughTheDay() {
    let events = [ev()]
    #expect(build(events, now: at(2026, 11, 30, 0, 1)).hash == build(events, now: at(2026, 11, 30, 23, 59)).hash)
    #expect(build(events, now: at(2026, 11, 30, 23, 59)).hash != build(events, now: at(2026, 12, 1, 0, 1)).hash)
}

@Test func generatedAtIsNow() {
    #expect(build([]).generatedAt == Int64(now.timeIntervalSince1970))
}

// MARK: kind

@Test func kinds() {
    #expect(SnapshotBuilder.kind(of: ev("Focus time")) == .focus)
    #expect(SnapshotBuilder.kind(of: ev("  focus time (via Clockwise)", organizer: .someoneElse, response: .pending)) == .focus)
    #expect(SnapshotBuilder.kind(of: ev("Focus")) == .focus)
    #expect(SnapshotBuilder.kind(of: ev("Focus group")) != .focus)

    #expect(SnapshotBuilder.kind(of: ev(organizer: .me, response: .accepted)) == .booked)
    #expect(SnapshotBuilder.kind(of: ev()) == .booked, "my own event without guests")
    #expect(SnapshotBuilder.kind(of: ev(writable: false)) == .other, "holiday / subscribed calendar")

    #expect(SnapshotBuilder.kind(of: ev(organizer: .someoneElse, response: .pending)) == .pending)
    #expect(SnapshotBuilder.kind(of: ev(organizer: .someoneElse, response: .accepted)) == .other)
    #expect(SnapshotBuilder.kind(of: ev(organizer: .none, response: .accepted)) == .other)
}

// MARK: filtering

@Test func dropsDeclinedAndCancelled() {
    let s = build([ev(id: "keep"), ev(id: "declined", response: .declined), ev(id: "cancelled", cancelled: true)])
    #expect(s.events.map(\.id) == ["keep@\(Int64(at(2026, 11, 30, 14).timeIntervalSince1970))"])
}

@Test func keepsOnlyEventsOverlappingTheWindow() {
    let s = build([
        ev("yesterday", at(2026, 11, 29, 9), at(2026, 11, 29, 10), id: "a"),
        ev("ends at midnight", at(2026, 11, 29, 23), at(2026, 11, 30), id: "b"),
        ev("overnight", at(2026, 11, 29, 23), at(2026, 11, 30, 1), id: "c"),
        ev("earlier today", at(2026, 11, 30, 8), at(2026, 11, 30, 9), id: "d"),
        ev("last day", at(2026, 12, 6, 22), at(2026, 12, 6, 23), id: "e"),
        ev("next week", at(2026, 12, 7), at(2026, 12, 7, 1), id: "f"),
    ])
    #expect(s.events.map(\.title) == ["overnight", "earlier today", "last day"])
}

// MARK: all-day

@Test func allDayEndsAtTheExclusiveMidnight() {
    // EventKit's form (23:59:59 of the last day) and the exclusive form give the same result.
    let eventKit = SnapshotBuilder.wireEvent(ev("Trip", at(2026, 12, 4), at(2026, 12, 5, 23, 59, 59), allDay: true), calendar: amsterdam)
    let exclusive = SnapshotBuilder.wireEvent(ev("Trip", at(2026, 12, 4), at(2026, 12, 6), allDay: true), calendar: amsterdam)
    #expect(eventKit.start == Int64(at(2026, 12, 4).timeIntervalSince1970))
    #expect(eventKit.end == Int64(at(2026, 12, 6).timeIntervalSince1970))
    #expect(exclusive == eventKit)
    #expect(eventKit.allDay)
}

@Test func oneDayAllDayEvent() {
    let e = SnapshotBuilder.wireEvent(ev("Sinterklaas", at(2026, 12, 5), at(2026, 12, 5, 23, 59, 59), allDay: true), calendar: amsterdam)
    #expect(e.end - e.start == 86_400)
}

@Test func allDayOnDSTDay() {
    let e = SnapshotBuilder.wireEvent(ev("Clocks change", at(2027, 3, 28), at(2027, 3, 28, 23, 59, 59), allDay: true), calendar: amsterdam)
    #expect(e.end == Int64(at(2027, 3, 29).timeIntervalSince1970))
    #expect(e.end - e.start == 23 * 3600)
}

@Test func allDayThatStartedBeforeTheWindowIsKept() {
    let s = build([ev("Holiday", at(2026, 11, 28), at(2026, 12, 1, 23, 59, 59), allDay: true)])
    #expect(s.events.count == 1)
}

// MARK: shape

@Test func sortsLikeTheDevice() {
    let nine = at(2026, 11, 30, 9)
    let s = build([
        ev("Later", at(2026, 11, 30, 11), at(2026, 11, 30, 12), id: "1"),
        ev("B", nine, at(2026, 11, 30, 10), id: "2"),
        ev("A", nine, at(2026, 11, 30, 10), id: "4"),
        ev("A", nine, at(2026, 11, 30, 10), id: "3"),
        ev("All day", at(2026, 11, 30), at(2026, 11, 30, 23, 59, 59), id: "5", allDay: true),
        ev("Midnight", at(2026, 11, 30), at(2026, 11, 30, 1), id: "6"),
    ])
    #expect(s.events.map { "\($0.title)/\($0.id.prefix(1))" } == ["All day/5", "Midnight/6", "A/3", "A/4", "B/2", "Later/1"])
}

@Test func idIsIdentifierAtStart() {
    let a = ev(id: "X:1", allDay: false)
    let b = ev("Meeting", at(2026, 12, 1, 14), at(2026, 12, 1, 15), id: "X:1")
    let s = build([a, b])
    #expect(s.events.map(\.id) == ["X:1@\(Int64(at(2026, 11, 30, 14).timeIntervalSince1970))",
                                   "X:1@\(Int64(at(2026, 12, 1, 14).timeIntervalSince1970))"])
}

@Test func blankLocationIsDropped() {
    #expect(build([ev(location: "  \n")]).events[0].location == nil)
    #expect(build([ev(location: " Room 306 ")]).events[0].location == "Room 306")
}

@Test func sameEventsSameHashRegardlessOfInputOrder() {
    let a = ev("A", id: "1"), b = ev("B", at(2026, 12, 1, 9), at(2026, 12, 1, 10), id: "2")
    #expect(build([a, b]).hash == build([b, a]).hash)
    #expect(build([a, b]).hashIsValid)
}
