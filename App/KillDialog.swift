import SwiftUI
import ProcWatchCore

/// Confirmation sheet for the kill flow: shows the target, then
/// SIGTERM → 5s grace → SIGKILL if still running. Cancel is the safe default
/// (Esc cancels; Kill requires an explicit click).
struct KillConfirmationView: View {
    let entry: StickyRetention.Entry
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Kill this process?")
                .font(.headline)
            Text(entry.command)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .truncationMode(.middle)
            Text("pid \(entry.pid) — sends SIGTERM, then SIGKILL after 5 seconds if it is still running.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Kill", role: .destructive, action: onConfirm)
            }
        }
        .padding(20)
        .frame(width: 400)
    }
}