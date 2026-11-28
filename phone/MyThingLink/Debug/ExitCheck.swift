import Foundation
import MyThingLinkKit

/// Phase 1 exit run-through, automated: a second fake device (MTU 23, no delays) driven
/// through every message type and fault, against the real calendar, settings and
/// notification centre. Ends by scheduling a real "Focus done" to check with the phone locked.
/// Run from the Debug tab, or launch with `-exitCheck` to print results and quit.
@MainActor @Observable
final class ExitCheck {
    struct Line: Identifiable {
        enum Status { case pass, fail, info }
        let id = UUID()
        let status: Status
        let text: String
        let detail: String
    }

    private(set) var lines: [Line] = []
    private(set) var running = false
    var failures: Int { lines.filter { $0.status == .fail }.count }

    @ObservationIgnored private let feed: CalendarFeed
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let notifier: UserNotifier
    @ObservationIgnored private let eventKit: EventKitCalendar

    static let finalAlertSeconds = 20

    init(feed: CalendarFeed, settings: AppSettings, notifier: UserNotifier, eventKit: EventKitCalendar) {
        self.feed = feed
        self.settings = settings
        self.notifier = notifier
        self.eventKit = eventKit
    }

    func run() async {
        guard !running else { return }
        running = true
        lines = []
        defer { running = false }
        emit(.info, "Exit check", Date.now.formatted(date: .abbreviated, time: .standard))

        let link = FakeLink(chunkDelay: .zero, connectDelay: .zero)
        link.maxValue = 20 // MTU 23: the most chunking
        let device = link.device
        device.autoHello = false
        let alerts = PomodoroAlerts(scheduler: notifier)
        let feed = self.feed, settings = self.settings
        let controller = PhoneController(link: link, sources: .init(
            time: { TimeSync(at: .now, in: .current) },
            calendar: { feed.snapshot() },
            config: { settings.config }))
        controller.onPomodoro = { alerts.handle($0) }

        func sent() -> [String] {
            device.received.compactMap {
                if case .ack = $0 { return nil }
                return MessageType.name(for: $0.typeCode)
            }
        }
        func errors() -> [String] {
            device.received.compactMap { if case .error(let e) = $0 { e.code } else { nil } }
        }
        func acks() -> Int {
            device.received.filter { if case .ack = $0 { true } else { false } }.count
        }

        // Link and sync
        controller.connect()
        await link.drain()
        check("Connect: phone sends Time", sent() == ["Time"],
              device.time.map { "\($0.zone), offset \($0.offsetS) s, next change \($0.nextDstChange.map(String.init) ?? "none")" } ?? "no Time")

        device.clearReceived()
        device.sendHello()
        await link.drain()
        check("Hello from a fresh device: Config and Calendar sent", sent() == ["Config", "Calendar"], sent().joined(separator: ", "))
        check("Device stored the current settings", device.config == settings.config)
        check("Calendar acked, phone knows the device has it",
              device.calendarHash != nil && controller.deviceCalendarHash == device.calendarHash, device.calendarHash ?? "none")

        device.clearReceived()
        device.sendHello()
        await link.drain()
        check("Hello with matching hashes: nothing resent", sent().isEmpty, sent().joined(separator: ", "))

        device.clearReceived()
        device.sendSyncRequest([.time, .calendar, .config])
        await link.drain()
        check("SyncRequest all: Time, Calendar, Config", sent() == ["Time", "Calendar", "Config"], sent().joined(separator: ", "))

        // Pomodoro → notifications
        let pomodoroSteps: [(String, () -> Void, Bool)] = [
            ("Focus started: notification pending", { device.sendPomodoroStarted(seconds: 600) }, true),
            ("Paused: notification removed", { device.sendPomodoro(.paused) }, false),
            ("Focus started without Time: pending", { device.sendPomodoroStartedWithoutTime(seconds: 600) }, true),
            ("Cancelled: removed", { device.sendPomodoro(.cancelled) }, false),
            ("Break started: pending", { device.sendPomodoroStarted(seconds: 600, phase: .break) }, true),
            ("Finished: removed", { device.sendPomodoro(.finished) }, false),
        ]
        for (name, action, expectPending) in pomodoroSteps {
            action()
            await link.drain()
            let pending = await notifier.pendingIDs().contains(PomodoroAlerts.id)
            check(name, pending == expectPending, pending ? "pending" : "none pending")
        }
        check("Every device message acked", controller.awaitingAck == 0 && errors().isEmpty,
              "\(acks()) acks, \(errors().count) errors")

        // Faults
        let acksBefore = acks()
        device.sendUnknownType()
        await link.drain()
        check("Unknown type: ignored, no ack, no error", acks() == acksBefore && errors().isEmpty)

        device.sendGarbageChunk()
        await link.drain()
        check("Garbage chunk: Error bad_frame", errors() == ["bad_frame"], errors().joined(separator: ", "))

        device.sendBadJSON()
        await link.drain()
        check("Bad JSON: Error bad_json", errors() == ["bad_frame", "bad_json"], errors().joined(separator: ", "))

        device.clearReceived()
        device.sendSyncRequest([.config])
        await link.drain()
        check("Link still works after faults", sent() == ["Config"])

        let seen = Set(controller.log.filter { $0.kind == .sent || $0.kind == .received }.compactMap(\.type))
        let missing = MessageType.allCases.filter { !seen.contains($0.rawValue) }.map(\.name)
        check("Every message type sent or handled", missing.isEmpty,
              missing.isEmpty ? "all \(MessageType.allCases.count)" : "missing: " + missing.joined(separator: ", "))

        // Real calendar
        let snapshot = feed.snapshot()
        let selected = eventKit.calendars.filter { settings.isSelected($0.id) }
        emit(.info, "Calendar access", "\(eventKit.access)")
        emit(.info, "Calendars sent", "\(selected.count) of \(eventKit.calendars.count): " + selected.map(\.title).joined(separator: ", "))
        check("Real calendar in the snapshot", !snapshot.events.isEmpty, "\(snapshot.events.count) events")
        let kinds = Dictionary(grouping: snapshot.events, by: \.kind.rawValue).mapValues(\.count)
        emit(.info, "Badges", ["focus", "booked", "pending", "other"].map { "\($0) \(kinds[$0] ?? 0)" }.joined(separator: ", "))
        let focusish = snapshot.events.filter { $0.title.localizedCaseInsensitiveContains("focus") }
        emit(.info, "Titles containing \"focus\"",
             focusish.isEmpty ? "none" : focusish.map { "\"\($0.title)\" → \($0.kind.rawValue)" }.joined(separator: "; "))
        if let bytes = try? Codec.encode(.calendar(snapshot)).count {
            let chunks = (bytes + 15) / 16
            check("Calendar fits and reassembled at MTU 23", device.calendar?.hash == snapshot.hash,
                  "\(bytes) B in \(chunks) chunks")
        }

        // Real notification for the locked-phone test
        await notifier.refreshPermission()
        check("Notification permission", notifier.permission == .granted, "\(notifier.permission)")
        device.sendPomodoroStarted(seconds: Self.finalAlertSeconds)
        await link.drain()
        let due = Date.now.addingTimeInterval(TimeInterval(Self.finalAlertSeconds))
        emit(.info, "LOCK THE PHONE NOW",
             "\"Focus done\" is due at \(due.formatted(date: .omitted, time: .standard)) (in \(Self.finalAlertSeconds) s)")

        controller.disconnect() // leaves the notification scheduled, like a dropped link
        emit(failures == 0 ? .pass : .fail, failures == 0 ? "All checks passed" : "\(failures) check(s) failed", "")
    }

    private func check(_ text: String, _ ok: Bool, _ detail: String = "") {
        emit(ok ? .pass : .fail, text, detail)
    }

    private func emit(_ status: Line.Status, _ text: String, _ detail: String) {
        lines.append(Line(status: status, text: text, detail: detail))
        let mark = switch status { case .pass: "PASS"; case .fail: "FAIL"; case .info: "    " }
        print("EXITCHECK \(mark) \(text)" + (detail.isEmpty ? "" : " | \(detail)"))
        fflush(stdout)
    }
}
