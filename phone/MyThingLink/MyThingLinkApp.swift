import SwiftUI
import MyThingLinkKit

@main
struct MyThingLinkApp: App {
    @State private var link: FakeLink
    @State private var controller: PhoneController
    @State private var eventKit: EventKitCalendar
    @State private var settings: AppSettings
    @State private var notifier: UserNotifier
    @State private var alerts: PomodoroAlerts
    @State private var exitCheck: ExitCheck
    private let feed: CalendarFeed
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let link = FakeLink()
        let eventKit = EventKitCalendar()
        let settings = AppSettings()
        let feed = CalendarFeed(eventKit: eventKit, settings: settings)
        let controller = PhoneController(
            link: link,
            sources: .init(
                time: { TimeSync(at: .now, in: .current) },
                calendar: { feed.snapshot() },
                config: { settings.config }))

        let notifier = UserNotifier()
        let alerts = PomodoroAlerts(scheduler: notifier)
        controller.onPomodoro = { alerts.handle($0) }

        // Calendar database, calendar selection or settings changed: send if the device's copy is stale.
        eventKit.onChange = { controller.pushIfChanged() }
        settings.onChange = { controller.pushIfChanged() }

        _link = State(initialValue: link)
        _controller = State(initialValue: controller)
        _eventKit = State(initialValue: eventKit)
        _settings = State(initialValue: settings)
        _notifier = State(initialValue: notifier)
        _alerts = State(initialValue: alerts)
        _exitCheck = State(initialValue: ExitCheck(feed: feed, settings: settings, notifier: notifier, eventKit: eventKit))
        self.feed = feed
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                StatusView(controller: controller, eventKit: eventKit, settings: settings, notifier: notifier, alerts: alerts)
                    .tabItem { Label("Status", systemImage: "dot.radiowaves.left.and.right") }
                SettingsView(controller: controller, eventKit: eventKit, settings: settings)
                    .tabItem { Label("Settings", systemImage: "gearshape") }
                DebugView(controller: controller, link: link, feed: feed, notifier: notifier, alerts: alerts, exitCheck: exitCheck)
                    .tabItem { Label("Debug", systemImage: "ladybug") }
            }
            .task {
                await notifier.requestPermission() // asks once; later launches just read the state
                // `xcrun devicectl device process launch --console --device <udid> <bundle id> -- -exitCheck`
                if ProcessInfo.processInfo.arguments.contains("-exitCheck") {
                    await exitCheck.run()
                    exit(exitCheck.failures == 0 ? 0 : 1)
                }
            }
            .onChange(of: scenePhase) { _, phase in
                guard phase == .active else { return }
                eventKit.refresh()
                Task { await notifier.refreshPermission() }
            }
        }
    }
}
