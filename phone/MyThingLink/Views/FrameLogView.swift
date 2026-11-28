import SwiftUI
import MyThingLinkKit

/// Every frame the phone sent or received, newest first. Tap a message to see its JSON.
struct FrameLogView: View {
    let controller: PhoneController

    var body: some View {
        List(controller.log.reversed()) { entry in
            if entry.payload.isEmpty {
                row(entry)
            } else {
                DisclosureGroup {
                    Text(entry.prettyPayload)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                } label: {
                    row(entry)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Frame log")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("Clear") { controller.clearLog() }
        }
        .overlay {
            if controller.log.isEmpty { ContentUnavailableView("No frames yet", systemImage: "tray") }
        }
    }

    private func row(_ entry: FrameLogEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon(entry.kind))
                .foregroundStyle(color(entry.kind))
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title)
                    .font(entry.kind == .sent || entry.kind == .received ? .body.weight(.medium) : .callout)
                if let seq = entry.seq {
                    Text("#\(seq) · \(entry.bytes) B · \(entry.chunks) chunk\(entry.chunks == 1 ? "" : "s")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(entry.time.formatted(.dateTime.hour().minute().second()))
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    private func icon(_ kind: FrameLogEntry.Kind) -> String {
        switch kind {
        case .sent: "arrow.up.right"
        case .received: "arrow.down.left"
        case .problem: "exclamationmark.triangle"
        case .info: "info.circle"
        }
    }

    private func color(_ kind: FrameLogEntry.Kind) -> Color {
        switch kind {
        case .sent: .blue
        case .received: .green
        case .problem: .orange
        case .info: .secondary
        }
    }
}
