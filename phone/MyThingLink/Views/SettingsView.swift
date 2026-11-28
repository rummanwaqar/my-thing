import SwiftUI
import MyThingLinkKit

struct SettingsView: View {
    let controller: PhoneController
    let eventKit: EventKitCalendar
    let settings: AppSettings

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        CalendarsView(eventKit: eventKit, settings: settings)
                    } label: {
                        LabeledContent("Calendars", value: calendarsLabel)
                    }
                } header: {
                    Text("Calendar")
                }

                Section {
                    ForEach(0..<DeviceConfig.presetCount, id: \.self) { i in
                        Stepper(value: binding(\.presets[i].focusMin), in: DeviceConfig.minutesRange) {
                            LabeledContent("Preset \(i + 1) focus", value: "\(settings.config.presets[i].focusMin) min")
                        }
                        Stepper(value: binding(\.presets[i].breakMin), in: DeviceConfig.minutesRange) {
                            LabeledContent("Preset \(i + 1) break", value: "\(settings.config.presets[i].breakMin) min")
                        }
                    }
                } header: {
                    Text("Pomodoro presets")
                }

                Section {
                    Stepper(value: binding(\.lockGraceS), in: DeviceConfig.lockGraceRange, step: 15) {
                        LabeledContent("Lock after", value: "\(settings.config.lockGraceS) s")
                    }
                    VStack(alignment: .leading) {
                        LabeledContent("Brightness", value: "\(settings.config.brightness)%")
                        Slider(value: brightness,
                               in: Double(DeviceConfig.brightnessRange.lowerBound)...Double(DeviceConfig.brightnessRange.upperBound),
                               step: 5)
                    }
                    Toggle("24-hour clock", isOn: binding(\.clock24h))
                } header: {
                    Text("my-thing")
                } footer: {
                    Text("Lock after: how long my-thing waits without your phone before locking.")
                }

                Section {
                    LabeledContent("my-thing has", value: syncLabel)
                    Button("Reset to defaults", role: .destructive) { settings.resetConfig() }
                        .disabled(settings.config == .defaults)
                }
            }
            .navigationTitle("Settings")
        }
    }

    private func binding<T>(_ path: WritableKeyPath<DeviceConfig, T>) -> Binding<T> {
        Binding(get: { settings.config[keyPath: path] },
                set: { value in settings.update { $0[keyPath: path] = value } })
    }

    private var brightness: Binding<Double> {
        Binding(get: { Double(settings.config.brightness) },
                set: { value in settings.update { $0.brightness = Int(value.rounded()) } })
    }

    private var syncLabel: String {
        let current = ConfigUpdate(config: settings.config).hash
        switch controller.deviceConfigHash {
        case current: return "these settings"
        case nil: return controller.linkState.isConnected ? "sending…" : "nothing yet"
        default: return controller.linkState.isConnected ? "sending…" : "older settings, sent on connect"
        }
    }

    private var calendarsLabel: String {
        switch eventKit.access {
        case .notDetermined: return "Not allowed yet"
        case .denied: return "No access"
        case .granted:
            let on = eventKit.calendars.filter { settings.isSelected($0.id) }.count
            return "\(on) of \(eventKit.calendars.count)"
        }
    }
}
