import SwiftUI
import MyThingLinkKit

/// Plays my-thing: drives the fake device and shows what it has stored.
struct DebugView: View {
    let controller: PhoneController
    @Bindable var link: FakeLink
    let feed: CalendarFeed
    let notifier: UserNotifier
    let alerts: PomodoroAlerts
    let exitCheck: ExitCheck

    var body: some View {
        @Bindable var device = link.device
        let connected = controller.linkState.isConnected

        NavigationStack {
            List {
                Section("Link") {
                    LabeledContent("State", value: controller.linkState.label)
                    Picker("Max value", selection: $link.maxValue) {
                        Text("20 (MTU 23)").tag(20)
                        Text("182 (MTU 185)").tag(182)
                        Text("512").tag(512)
                    }
                    Toggle("Hello on connect", isOn: $device.autoHello)
                    if connected {
                        Button("Device disconnects", role: .destructive) { controller.disconnect() }
                    } else {
                        Button("Device connects") { controller.connect() }
                    }
                }

                Section("Device sends") {
                    Button("Hello") { device.sendHello() }
                    Button("SyncRequest: all") { device.sendSyncRequest([.time, .calendar, .config]) }
                    Button("SyncRequest: time") { device.sendSyncRequest([.time]) }
                    Button("SyncRequest: calendar") { device.sendSyncRequest([.calendar]) }
                    Button("SyncRequest: config") { device.sendSyncRequest([.config]) }
                }
                .disabled(!connected)

                Section {
                    Button("Focus started (10 s)") { device.sendPomodoroStarted(seconds: 10) }
                    Button("Focus started, no Time (10 s)") { device.sendPomodoroStartedWithoutTime(seconds: 10) }
                    Button("Paused") { device.sendPomodoro(.paused) }
                    Button("Cancelled") { device.sendPomodoro(.cancelled) }
                    Button("Finished") { device.sendPomodoro(.finished) }
                    Button("Break started (10 s)") { device.sendPomodoroStarted(seconds: 10, phase: .break) }
                } header: {
                    Text("Pomodoro")
                } footer: {
                    Text(notificationStatus)
                }
                .disabled(!connected)

                Section("Faults") {
                    Button("Unknown message type") { device.sendUnknownType() }
                    Button("Garbage chunk") { device.sendGarbageChunk() }
                    Button("Bad JSON") { device.sendBadJSON() }
                }
                .disabled(!connected)

                Section("Device has stored") {
                    if let t = device.time {
                        LabeledContent("Time", value: deviceClock(t))
                        LabeledContent("Zone", value: "\(t.zone), UTC\(offset(t.offsetS))")
                        LabeledContent("Next change", value: nextChange(t))
                    } else {
                        LabeledContent("Time", value: "none")
                    }
                    LabeledContent("Config", value: device.configHash ?? "none")
                    LabeledContent("Calendar", value: device.calendar.map { "\($0.events.count) events, \($0.hash)" } ?? "none")
                    Button("Forget stored data", role: .destructive) { device.forgetStoredData() }
                }

                Section {
                    NavigationLink {
                        ExitCheckView(check: exitCheck)
                    } label: {
                        Label("Phase 1 exit check", systemImage: "checklist")
                    }
                    NavigationLink("Calendar snapshot") {
                        SnapshotView(controller: controller, feed: feed, maxValue: link.maxValue)
                    }
                    NavigationLink("Frame log (\(controller.log.count))") { FrameLogView(controller: controller) }
                }
            }
            .navigationTitle("Fake device")
        }
    }

    private var notificationStatus: String {
        switch notifier.permission {
        case .denied: return "Notifications are off for MyThing Link in iOS Settings."
        case .unknown: return "Notification permission not granted yet."
        case .granted: break
        }
        if let error = notifier.lastError { return "Notification error: \(error)" }
        guard let s = alerts.scheduled else { return "No notification scheduled." }
        let what = s.phase == .break ? "Break over" : "Focus done"
        let at = s.at.formatted(date: .omitted, time: .standard)
        return s.at > .now ? "\"\(what)\" scheduled for \(at)." : "\"\(what)\" was due at \(at)."
    }

    /// The time as the device would show it, from the moment it got `Time`, in the
    /// device's offset (not the phone's zone).
    private func deviceClock(_ t: TimeSync) -> String {
        "\(format(t.utc, offsetS: t.offsetS)) (received)"
    }

    private func nextChange(_ t: TimeSync) -> String {
        guard let at = t.nextDstChange, let next = t.nextOffsetS else { return "none" }
        return "\(format(at, offsetS: next, withDate: true)) → UTC\(offset(next))"
    }

    private func format(_ epoch: Int64, offsetS: Int, withDate: Bool = false) -> String {
        var style = Date.FormatStyle(timeZone: TimeZone(secondsFromGMT: offsetS)!).hour().minute().second()
        if withDate { style = style.day().month(.abbreviated).year() }
        return Date(timeIntervalSince1970: TimeInterval(epoch)).formatted(style)
    }

    private func offset(_ seconds: Int) -> String {
        let sign = seconds < 0 ? "−" : "+"
        let m = abs(seconds) / 60
        return String(format: "%@%02d:%02d", sign, m / 60, m % 60)
    }
}
