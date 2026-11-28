import Foundation
import Observation

/// Schedules local notifications. Implemented over UNUserNotificationCenter in the app.
@MainActor
public protocol NotificationScheduler: AnyObject {
    /// Replaces any pending notification with the same id.
    func schedule(id: String, at date: Date, title: String, body: String)
    /// Removes a pending notification; one already delivered stays.
    func cancel(id: String)
}

/// Turns the device's Pomodoro events into one pre-scheduled notification. Because it
/// is scheduled up front, it fires even if Bluetooth drops or iOS suspends the app.
@MainActor @Observable
public final class PomodoroAlerts {
    public static let id = "pomodoro"

    public struct Scheduled: Equatable, Sendable {
        public var at: Date
        public var phase: PomodoroPhase
    }

    /// The pending notification, if any (as far as this app knows).
    public private(set) var scheduled: Scheduled?

    @ObservationIgnored private let scheduler: any NotificationScheduler
    @ObservationIgnored private let now: () -> Date

    public init(scheduler: any NotificationScheduler, now: @escaping () -> Date = Date.init) {
        self.scheduler = scheduler
        self.now = now
    }

    public func handle(_ update: PomodoroUpdate) {
        switch update.event {
        case .started, .breakStarted:
            let phase = update.phase ?? (update.event == .breakStarted ? .break : .focus)
            guard let end = endDate(update) else { return } // nothing to schedule from
            guard end > now() else {
                // Already over (clock skew, late delivery): don't alert, and drop any older one.
                cancel()
                return
            }
            let (title, body) = phase == .break
                ? ("Break over", "Ready for the next focus?")
                : ("Focus done", "Time for a break.")
            scheduler.schedule(id: Self.id, at: end, title: title, body: body)
            scheduled = Scheduled(at: end, phase: phase)

        case .paused, .cancelled, .finished:
            // `finished` only confirms; removing the pending one covers an early finish.
            cancel()

        default:
            break // unknown events from a newer device
        }
    }

    private func endDate(_ u: PomodoroUpdate) -> Date? {
        if let endsAt = u.endsAt { return Date(timeIntervalSince1970: TimeInterval(endsAt)) }
        if let remaining = u.remainingS { return now().addingTimeInterval(TimeInterval(remaining)) }
        return nil
    }

    private func cancel() {
        scheduler.cancel(id: Self.id)
        scheduled = nil
    }
}
