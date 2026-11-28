import Foundation
import Testing
@testable import MyThingLinkKit

@MainActor
final class RecordingScheduler: NotificationScheduler {
    enum Call: Equatable {
        case schedule(id: String, at: Date, title: String)
        case cancel(id: String)
    }
    var calls: [Call] = []

    func schedule(id: String, at date: Date, title: String, body: String) {
        calls.append(.schedule(id: id, at: date, title: title))
    }

    func cancel(id: String) {
        calls.append(.cancel(id: id))
    }
}

private let now = Date(timeIntervalSince1970: 1796025300)
private let epoch: Int64 = 1796025300
private func later(_ s: Int) -> Date { now.addingTimeInterval(TimeInterval(s)) }

@MainActor @Suite struct PomodoroAlertsTests {
    let scheduler = RecordingScheduler()
    let alerts: PomodoroAlerts

    init() {
        alerts = PomodoroAlerts(scheduler: scheduler, now: { now })
    }

    @Test func startedSchedulesAtEndsAt() {
        alerts.handle(PomodoroUpdate(event: .started, phase: .focus, endsAt: epoch + 1500))
        #expect(scheduler.calls == [.schedule(id: "pomodoro", at: later(1500), title: "Focus done")])
        #expect(alerts.scheduled == .init(at: later(1500), phase: .focus))
    }

    @Test func startedWithoutTimeUsesRemaining() {
        alerts.handle(PomodoroUpdate(event: .started, phase: .focus, remainingS: 10))
        #expect(scheduler.calls == [.schedule(id: "pomodoro", at: later(10), title: "Focus done")])
    }

    @Test func breakHasItsOwnText() {
        alerts.handle(PomodoroUpdate(event: .breakStarted, phase: .break, endsAt: epoch + 300))
        #expect(scheduler.calls == [.schedule(id: "pomodoro", at: later(300), title: "Break over")])
    }

    @Test func breakStartedWithoutPhaseIsStillABreak() {
        alerts.handle(PomodoroUpdate(event: .breakStarted, endsAt: epoch + 300))
        #expect(alerts.scheduled?.phase == .break)
    }

    @Test func aRepeatedOrResumedStartReplacesTheSameNotification() {
        alerts.handle(PomodoroUpdate(event: .started, phase: .focus, endsAt: epoch + 1500))
        alerts.handle(PomodoroUpdate(event: .started, phase: .focus, endsAt: epoch + 1500))
        alerts.handle(PomodoroUpdate(event: .started, phase: .focus, endsAt: epoch + 1800))
        #expect(Set(scheduler.calls.map { if case .schedule(let id, _, _) = $0 { id } else { "" } }) == ["pomodoro"])
        #expect(alerts.scheduled?.at == later(1800))
    }

    @Test(arguments: [PomodoroEvent.paused, .cancelled, .finished])
    func stopEventsCancel(_ event: PomodoroEvent) {
        alerts.handle(PomodoroUpdate(event: .started, phase: .focus, endsAt: epoch + 1500))
        alerts.handle(PomodoroUpdate(event: event, phase: .focus))
        #expect(scheduler.calls.last == .cancel(id: "pomodoro"))
        #expect(alerts.scheduled == nil)
    }

    @Test func endInThePastDoesNotAlertAndDropsTheOldOne() {
        alerts.handle(PomodoroUpdate(event: .started, phase: .focus, endsAt: epoch + 1500))
        alerts.handle(PomodoroUpdate(event: .breakStarted, phase: .break, endsAt: epoch - 5))
        #expect(scheduler.calls.last == .cancel(id: "pomodoro"))
        #expect(alerts.scheduled == nil)
    }

    @Test func endingExactlyNowIsInThePast() {
        alerts.handle(PomodoroUpdate(event: .started, phase: .focus, endsAt: epoch))
        #expect(scheduler.calls == [.cancel(id: "pomodoro")])
    }

    @Test func startedWithNoEndIsIgnored() {
        alerts.handle(PomodoroUpdate(event: .started, phase: .focus))
        #expect(scheduler.calls.isEmpty)
    }

    @Test func unknownEventIsIgnored() {
        alerts.handle(PomodoroUpdate(event: .started, phase: .focus, endsAt: epoch + 1500))
        alerts.handle(PomodoroUpdate(event: PomodoroEvent(rawValue: "snoozed")))
        #expect(scheduler.calls.count == 1)
        #expect(alerts.scheduled != nil)
    }

    @Test func endToEndThroughTheFakeDevice() async {
        let h = Harness()
        let alerts = PomodoroAlerts(scheduler: scheduler, now: { Harness.date })
        h.controller.onPomodoro = { alerts.handle($0) }
        await h.connect()
        h.device.sendPomodoroStarted(seconds: 10)
        h.device.sendPomodoro(.paused)
        await h.link.drain()
        #expect(scheduler.calls == [
            .schedule(id: "pomodoro", at: Harness.date.addingTimeInterval(10), title: "Focus done"),
            .cancel(id: "pomodoro"),
        ])
    }
}
