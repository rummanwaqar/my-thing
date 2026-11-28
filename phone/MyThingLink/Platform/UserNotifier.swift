import UserNotifications
import MyThingLinkKit

/// `NotificationScheduler` over UNUserNotificationCenter. Also shows banners while the
/// app is open, which iOS doesn't do by default.
@MainActor @Observable
final class UserNotifier: NSObject, NotificationScheduler, UNUserNotificationCenterDelegate {
    enum Permission { case unknown, granted, denied }

    private(set) var permission: Permission = .unknown
    private(set) var lastError: String?

    @ObservationIgnored private let center = UNUserNotificationCenter.current()

    override init() {
        super.init()
        center.delegate = self
    }

    func requestPermission() async {
        do {
            _ = try await center.requestAuthorization(options: [.alert, .sound])
        } catch {
            lastError = error.localizedDescription
        }
        await refreshPermission()
    }

    func refreshPermission() async {
        let status = await center.notificationSettings().authorizationStatus
        permission = switch status {
        case .authorized, .provisional, .ephemeral: .granted
        case .denied: .denied
        default: .unknown
        }
    }

    /// Ids of notifications scheduled but not yet delivered.
    func pendingIDs() async -> [String] {
        await center.pendingNotificationRequests().map(\.identifier)
    }

    // MARK: NotificationScheduler

    func schedule(id: String, at date: Date, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
        // Completion-handler form, called synchronously, so a cancel issued right after
        // is applied after this add (the async form could reorder them).
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger)) { [weak self] error in
            guard let error else { return }
            Task { @MainActor in self?.lastError = error.localizedDescription }
        }
    }

    func cancel(id: String) {
        center.removePendingNotificationRequests(withIdentifiers: [id])
    }

    // MARK: UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}
