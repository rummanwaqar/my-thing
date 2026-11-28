import SwiftUI
import MyThingLinkKit

/// The `Calendar` message as the device would receive it right now.
struct SnapshotView: View {
    let controller: PhoneController
    let feed: CalendarFeed
    let maxValue: Int

    @State private var snapshot: CalendarSnapshot?

    var body: some View {
        List {
            if let s = snapshot {
                Section {
                    LabeledContent("Events", value: "\(s.events.count)")
                    LabeledContent("Size", value: sizeLabel(s))
                    LabeledContent("Window", value: windowLabel(s))
                    LabeledContent("Hash", value: s.hash)
                    LabeledContent("Device has", value: deviceLabel(s))
                    Button("Send now") { controller.send(.calendar(s)) }
                        .disabled(!controller.linkState.isConnected)
                }
                ForEach(days(s), id: \.day) { day in
                    Section(day.day.formatted(.dateTime.weekday(.wide).day().month())) {
                        ForEach(day.events, id: \.id) { EventRow(event: $0) }
                    }
                }
            }
        }
        .navigationTitle("Calendar snapshot")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Rebuild") { snapshot = feed.snapshot() } }
        .onAppear { snapshot = feed.snapshot() }
    }

    private func sizeLabel(_ s: CalendarSnapshot) -> String {
        guard let bytes = try? Codec.encode(.calendar(s)).count else { return "?" }
        let chunks = max(1, Int((Double(bytes) / Double(maxValue - Framing.headerSize)).rounded(.up)))
        return "\(bytes) B, \(chunks) chunks at \(maxValue)"
    }

    private func windowLabel(_ s: CalendarSnapshot) -> String {
        let f = Date.FormatStyle().weekday(.abbreviated).day().month(.abbreviated).hour().minute()
        return "\(date(s.windowStart).formatted(f)) – \(date(s.windowEnd).formatted(f))"
    }

    private func deviceLabel(_ s: CalendarSnapshot) -> String {
        guard let h = controller.deviceCalendarHash else { return "nothing" }
        return h == s.hash ? "this snapshot" : "older (\(h))"
    }

    /// Grouped by local start day; all-day events that started earlier go under the window's first day.
    private func days(_ s: CalendarSnapshot) -> [(day: Date, events: [CalendarEvent])] {
        let first = date(s.windowStart)
        let grouped = Dictionary(grouping: s.events) { max(Calendar.current.startOfDay(for: date($0.start)), first) }
        return grouped.map { ($0.key, $0.value) }.sorted { $0.day < $1.day }
    }
}

private func date(_ epoch: Int64) -> Date { Date(timeIntervalSince1970: TimeInterval(epoch)) }

private struct EventRow: View {
    let event: CalendarEvent

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            KindBadge(kind: event.kind)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title.isEmpty ? "(no title)" : event.title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Circle().fill(Color(hex: event.color)).frame(width: 8, height: 8)
        }
    }

    private var detail: String {
        let time = event.allDay ? "all day"
            : "\(date(event.start).formatted(date: .omitted, time: .shortened))–\(date(event.end).formatted(date: .omitted, time: .shortened))"
        return ([time, event.calendar] + (event.location.map { [$0] } ?? [])).joined(separator: " · ")
    }
}

/// The device's lettered badges (`calendar::Kind`).
struct KindBadge: View {
    let kind: EventKind

    var body: some View {
        Text(letter)
            .font(.caption.weight(.bold))
            .foregroundStyle(.white)
            .frame(width: 20, height: 20)
            .background(Circle().fill(Color(hex: color)))
    }

    private var letter: String {
        switch kind {
        case .focus: "F"
        case .booked: "T"
        case .pending: "W"
        default: "P"
        }
    }

    private var color: String {
        switch kind {
        case .focus: "#8e2c88"
        case .booked: "#ff6319"
        case .pending: "#0039a6"
        default: "#007a33"
        }
    }
}
