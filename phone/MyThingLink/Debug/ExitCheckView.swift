import SwiftUI

struct ExitCheckView: View {
    let check: ExitCheck

    var body: some View {
        List {
            Section {
                Button(check.running ? "Running…" : "Run exit check") { Task { await check.run() } }
                    .disabled(check.running)
            } footer: {
                Text("Uses a separate fake device at MTU 23, your real calendar and settings, and real notifications. Ends by scheduling \"Focus done\" in \(ExitCheck.finalAlertSeconds) s: lock the phone and wait for it.")
            }
            if !check.lines.isEmpty {
                Section("Results") {
                    ForEach(check.lines) { line in
                        HStack(alignment: .firstTextBaseline) {
                            Image(systemName: icon(line.status)).foregroundStyle(color(line.status))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(line.text)
                                if !line.detail.isEmpty {
                                    Text(line.detail).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Exit check")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func icon(_ s: ExitCheck.Line.Status) -> String {
        switch s { case .pass: "checkmark.circle.fill"; case .fail: "xmark.octagon.fill"; case .info: "info.circle" }
    }

    private func color(_ s: ExitCheck.Line.Status) -> Color {
        switch s { case .pass: .green; case .fail: .red; case .info: .secondary }
    }
}
