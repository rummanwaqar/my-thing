import SwiftUI
import MyThingLinkKit

/// Pick which calendars go to my-thing.
struct CalendarsView: View {
    let eventKit: EventKitCalendar
    let settings: AppSettings
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            switch eventKit.access {
            case .notDetermined:
                Section {
                    Button("Allow calendar access") { Task { await eventKit.requestAccess() } }
                } footer: {
                    Text("Reads the calendars added in iOS Settings → Calendar → Accounts.")
                }
            case .denied:
                Section {
                    Button("Open Settings") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
                } footer: {
                    Text("Calendar access is off. Turn on Full Access for MyThing Link in Settings.")
                }
            case .granted:
                if eventKit.calendars.isEmpty {
                    Text("No calendars. Add accounts in iOS Settings → Calendar → Accounts.")
                        .foregroundStyle(.secondary)
                }
                ForEach(groups, id: \.source) { group in
                    Section(group.source) {
                        ForEach(group.calendars) { cal in
                            Toggle(isOn: binding(cal.id)) {
                                Label {
                                    Text(cal.title)
                                } icon: {
                                    Circle().fill(Color(hex: cal.color)).frame(width: 12, height: 12)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Calendars")
    }

    private var groups: [(source: String, calendars: [CalendarInfo])] {
        Dictionary(grouping: eventKit.calendars, by: \.source)
            .map { ($0.key, $0.value) }
            .sorted { $0.source < $1.source }
    }

    private func binding(_ id: String) -> Binding<Bool> {
        Binding(get: { settings.isSelected(id) },
                set: { settings.setSelected(id, $0, all: eventKit.calendars.map(\.id)) })
    }
}

extension Color {
    /// "#rrggbb"; grey if unreadable.
    init(hex: String) {
        let v = UInt32(hex.dropFirst(), radix: 16) ?? 0x888888
        self.init(red: Double(v >> 16 & 0xFF) / 255, green: Double(v >> 8 & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}
