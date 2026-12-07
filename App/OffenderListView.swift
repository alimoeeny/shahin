import SwiftUI
import ProcWatchCore

/// Window content: the live (and sticky-retained) offender list.
/// Active rows render fully; resolved rows are dimmed with a "resolved" tag.
struct OffenderListView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "waveform")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text("procwatch")
                    .font(.title2)
                    .fontWeight(.semibold)
                Spacer()
                headerStatus
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)

            Divider().padding(.top, 10)

            if model.offenders.isEmpty {
                emptyState
            } else {
                offenderList
            }
        }
        .frame(minWidth: 480, minHeight: 300)
    }

    private var headerStatus: some View {
        Group {
        if model.collectionFailed {
            HStack(spacing: 4) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                Text("collection failing — retrying")
                    .foregroundStyle(.secondary)
            }
            .font(.caption)
        } else if let lastScanAt = model.lastScanAt {
            Text("scanned \(ageString(since: lastScanAt))")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            Text("starting…")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        }
    }

    private func ageString(since date: Date) -> String {
        let seconds = Int(Date().timeIntervalSince(date))
        if seconds < 5 { return "just now" }
        if seconds < 60 { return "\(seconds)s ago" }
        let minutes = seconds / 60
        return "\(minutes)m ago"
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 40))
                .foregroundStyle(.green)
            Text("Nothing exceeding thresholds")
                .font(.title3)
                .fontWeight(.semibold)
            Text("All processes within thresholds. Offenders appear here as they become misbehaving.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 340)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var offenderList: some View {
        List {
            ForEach(model.offenders) { entry in
                offenderRow(entry)
            }
        }
        .listStyle(.inset)
        .padding(.top, 6)
    }

    private func offenderRow(_ entry: StickyRetention.Entry) -> some View {
        let key = Whitelist.key(for: entry.command)
        let isWhitelisted = model.whitelisted.contains(key)

        return HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.command)
                        .fontWeight(.medium)
                    Text("pid \(entry.pid)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text("\(String(format: "%.1f", entry.cpuPercent))% cpu   \(formatMB(entry.rssKB))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            tagView(entry: entry, isWhitelisted: isWhitelisted)
        }
        .padding(.vertical, 4)
        .opacity(entry.isActive ? 1.0 : 0.65)
    }

    private func tagView(entry: StickyRetention.Entry, isWhitelisted: Bool) -> some View {
        HStack(spacing: 4) {
            if isWhitelisted {
                tag("whitelisted", color: .secondary)
            }
            if !entry.isActive {
                tag("resolved", color: .blue)
            }
        }
    }

    private func tag(_ label: String, color: Color) -> some View {
        Text(label)
            .font(.caption2)
            .fontWeight(.medium)
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.15))
            .clipShape(Capsule())
    }

    private func formatMB(_ rssKB: Int) -> String {
        let mb = Double(rssKB) / 1024.0
        return String(format: "%.1f MB", mb)
    }
}

#Preview {
    OffenderListView(model: AppModel())
}
