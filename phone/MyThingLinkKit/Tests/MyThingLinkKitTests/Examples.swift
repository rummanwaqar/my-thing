import Foundation
@testable import MyThingLinkKit

/// One example per message (variant). Source of truth for `phone/protocol/frames/`.
/// Times: Monday 30 Nov 2026, Europe/Amsterdam (UTC+1).
enum Examples {
    static let maxValue = 20 // ATT MTU 23, the BLE minimum

    static let calendar = CalendarSnapshot(
        generatedAt: 1796025300,       // 08:55 local
        windowStart: 1796025300,
        windowEnd: 1796630100,         // +7 days
        events: [
            CalendarEvent(id: "6A1F0C2E-77B4-4E0A-9C51-2B8E3D4F5A60:1@1796027400", title: "Standup",
                          start: 1796027400, end: 1796028300, allDay: false,
                          calendar: "Work", color: "#1a73e8", location: "285W 5th-4FL-Room 306 (6)", kind: .booked),
            CalendarEvent(id: "0B9D2A41-3C5E-4F60-8A71-92B3C4D5E6F7:1@1796029200", title: "Focus time",
                          start: 1796029200, end: 1796036400, allDay: false,
                          calendar: "Work", color: "#1a73e8", kind: .focus),
            CalendarEvent(id: "C3D4E5F6-0718-4293-A4B5-C6D7E8F90A1B:1@1796043600", title: "Café met Zoë ☕",
                          start: 1796043600, end: 1796047200, allDay: false,
                          calendar: "Work", color: "#1a73e8", location: "Main Conference Room (311)", kind: .pending),
            CalendarEvent(id: "9E8D7C6B-5A49-4382-9170-6F5E4D3C2B1A:1@1796425200", title: "Sinterklaas",
                          start: 1796425200, end: 1796511600, allDay: true,
                          calendar: "Family", color: "#33b679", kind: .other),
        ])

    /// (file name, seq, message)
    static let all: [(name: String, seq: UInt8, message: Message)] = [
        ("hello", 0, .hello(Hello(firmware: "0.1.0", configHash: "1f2e3d4c5b6a7980",
                                  calendarHash: "0a1b2c3d4e5f6071", lastTimeSync: 1796025000))),
        ("hello-first-boot", 0, .hello(Hello(firmware: "0.1.0"))),
        ("sync-request", 1, .syncRequest(SyncRequest(want: [.time, .calendar, .config]))),
        ("pomodoro-started", 2, .pomodoro(PomodoroUpdate(event: .started, phase: .focus, endsAt: 1796027100))),
        ("pomodoro-started-no-time", 3, .pomodoro(PomodoroUpdate(event: .started, phase: .focus, remainingS: 1500))),
        ("pomodoro-paused", 4, .pomodoro(PomodoroUpdate(event: .paused, phase: .focus))),
        ("pomodoro-cancelled", 5, .pomodoro(PomodoroUpdate(event: .cancelled, phase: .focus))),
        ("pomodoro-finished", 6, .pomodoro(PomodoroUpdate(event: .finished, phase: .focus))),
        ("pomodoro-break-started", 7, .pomodoro(PomodoroUpdate(event: .breakStarted, phase: .break, endsAt: 1796027400))),
        ("time", 0, .time(TimeSync(utc: 1796025300, offsetS: 3600, zone: "Europe/Amsterdam",
                                   nextDstChange: 1806195600, nextOffsetS: 7200))),
        ("calendar", 1, .calendar(calendar)),
        ("config", 2, .config(ConfigUpdate(config: .defaults))),
        ("ack", 3, .ack(Ack(seq: 1))),
        ("error", 4, .error(ErrorReport(seq: 9, code: "bad_json", message: "expected key \"want\""))),
    ]

    static func event(_ i: Int) -> CalendarEvent {
        CalendarEvent(id: "\(UUID().uuidString):1@\(1796025300 + i * 3600)",
                      title: "Event number \(i) with a reasonably long title",
                      start: 1796025300 + Int64(i) * 3600, end: 1796025300 + Int64(i) * 3600 + 1800,
                      allDay: false, calendar: "Work", color: "#1a73e8",
                      location: "Main Conference Room (311)", kind: .other)
    }
}
