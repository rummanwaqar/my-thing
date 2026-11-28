import SwiftUI
import MyThingLinkKit

/// Everything worth knowing at a glance: link, sync, permissions, signing expiry.
struct StatusView: View {
    let controller: PhoneController
    let eventKit: EventKitCalendar
    let settings: AppSettings
    let notifier: UserNotifier
    let alerts: PomodoroAlerts

    var body: some View {
        NavigationStack {
            List {
                Section("my-thing") {
                    LabeledContent {
                        Text(controller.linkState.label)
                    } label: {
                        Label { Text("Link") } icon: {
                            Circle().fill(linkColor).frame(width: 10, height: 10)
                        }
                    }
                    if let hello = controller.device {
                        LabeledContent("Firmware", value: hello.firmware)
                        LabeledContent("Protocol", value: protocolLabel(hello))
                        LabeledContent("Its last Time", value: hello.lastTimeSync.map { time(Date(timeIntervalSince1970: TimeInterval($0))) } ?? "none since boot")
                    } else {
                        LabeledContent("Device", value: "never seen")
                    }
                    if controller.awaitingAck > 0 {
                        LabeledContent("Awaiting ack", value: "\(controller.awaitingAck)")
                    }
                }

                Section("Sent to my-thing") {
                    syncRow("Time", .time)
                    syncRow("Calendar", .calendar)
                    syncRow("Config", .config)
                }

                Section("Notifications") {
                    LabeledContent("Permission", value: permissionLabel)
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        LabeledContent("Pomodoro alert", value: alertLabel(now: context.date))
                    }
                }

                Section("Calendar") {
                    LabeledContent("Access", value: calendarAccessLabel)
                    if eventKit.access == .granted {
                        let on = eventKit.calendars.filter { settings.isSelected($0.id) }.count
                        LabeledContent("Calendars sent", value: "\(on) of \(eventKit.calendars.count)")
                    }
                }

                Section {
                    LabeledContent("Install expires", value: expiryLabel)
                } header: {
                    Text("App")
                } footer: {
                    Text(expiryFooter)
                        .foregroundStyle(expiryUrgent ? .red : .secondary)
                }

                if let error = controller.lastError {
                    Section {
                        Text(error).font(.callout)
                        Button("Clear") { controller.clearError() }
                    } header: {
                        Text("Last error")
                    }
                }
            }
            .navigationTitle("Status")
        }
    }

    // MARK: rows

    private func syncRow(_ title: String, _ type: MessageType) -> some View {
        let sent = controller.lastSent[type.rawValue]
        let acked = controller.lastAcked[type.rawValue]
        let value: String
        switch (sent, acked) {
        case (nil, _): value = "never"
        case let (s?, a?) where a >= s: value = "\(time(s)), acked"
        case let (s?, _): value = "\(time(s)), no ack yet"
        }
        return LabeledContent(title, value: value)
    }

    private var linkColor: Color {
        switch controller.linkState {
        case .connected: .green
        case .connecting: .yellow
        case .idle, .disconnected: .gray
        }
    }

    private func protocolLabel(_ hello: Hello) -> String {
        hello.protocolVersion == MyThingLinkKit.protocolVersion
            ? "v\(hello.protocolVersion)"
            : "v\(hello.protocolVersion) (app speaks v\(MyThingLinkKit.protocolVersion))"
    }

    private var permissionLabel: String {
        switch notifier.permission {
        case .granted: "allowed"
        case .denied: "off in iOS Settings"
        case .unknown: "not asked yet"
        }
    }

    private func alertLabel(now: Date) -> String {
        guard let s = alerts.scheduled, s.at > now else { return "none pending" }
        let what = s.phase == .break ? "Break over" : "Focus done"
        let left = Int(s.at.timeIntervalSince(now).rounded(.up))
        return "\(what) in \(left / 60):\(String(format: "%02d", left % 60))"
    }

    private var calendarAccessLabel: String {
        switch eventKit.access {
        case .granted: "full access"
        case .denied: "off in iOS Settings"
        case .notDetermined: "not asked yet"
        }
    }

    // MARK: signing expiry

    private var expiryLabel: String {
        guard let expiry = ProvisioningProfile.expiry else { return "unknown (simulator?)" }
        return expiry.formatted(date: .abbreviated, time: .shortened)
    }

    private var daysLeft: Int? {
        ProvisioningProfile.expiry.map { Int(($0.timeIntervalSinceNow / 86_400).rounded(.down)) }
    }

    private var expiryUrgent: Bool { (daysLeft ?? 99) < 2 }

    private var expiryFooter: String {
        guard let days = daysLeft else { return "Free signing lasts 7 days; re-run from Xcode before then." }
        switch days {
        case ..<0: return "Expired. Re-run from Xcode." // (never seen: iOS won't launch it)
        case 0: return "Expires within a day. Re-run from Xcode today, or my-thing loses its phone link."
        case 1: return "1 day left. Re-run from Xcode soon."
        default: return "\(days) days left. Re-run from Xcode before then to keep the phone link."
        }
    }

    private func time(_ date: Date) -> String {
        Calendar.current.isDateInToday(date)
            ? date.formatted(date: .omitted, time: .standard)
            : date.formatted(date: .abbreviated, time: .shortened)
    }
}
