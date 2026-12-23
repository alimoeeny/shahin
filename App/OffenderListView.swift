import SwiftUI
import ProcWatchCore

/// Window content: the live (and sticky-retained) offender list.
/// Active rows render fully; resolved rows are dimmed with a "resolved" tag.
struct OffenderListView: View {
    @ObservedObject var model: AppModel

    /// History rows shown before the "+N older events" line; the model caps at 200.
    private static let historyPreviewCount = 15

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "waveform")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text("procwatch")
                    .font(.title2)
                    .fontWeight(.semibold)
                if let versionLabel = model.versionLabel {
                    Text(versionLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: { model.clearAll() }) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.plain)
                .help("Clear retained entries")
                .disabled(model.offenders.isEmpty)
                headerStatus
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)

            Divider().padding(.top, 10)

            if model.isMeasuring {
                Text("Still measuring resource use…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: model.offenders.isEmpty ? .infinity : nil)
                    .padding(.top, model.offenders.isEmpty ? 0 : 8)
            }
            if !model.offenders.isEmpty {
                offenderList
            } else if !model.isMeasuring {
                emptyState
            }

            Divider().padding(.top, 10)

            historySection

            Divider().padding(.top, 10)

            footer
        }
        .frame(minWidth: 480, minHeight: 300)
        .sheet(item: $model.pendingKill) { entry in
            KillConfirmationView(entry: entry,
                                 onConfirm: { model.confirmKill() },
                                 onCancel: { model.cancelKill() })
        }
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
            Text("No resource hogs detected")
                .font(.title3)
                .fontWeight(.semibold)
            Text("Processes appear here when high CPU or memory use is sustained.")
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
                VStack(alignment: .leading, spacing: 4) {
                    offenderRow(entry)
                    ProcessDetailsControl(entry: entry, terminal: model.terminals[entry.identity])
                }
                .listRowBackground(entry.isActive ? nil : Color.gray.opacity(0.15))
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
                    Text("PID \(entry.pid, format: .number.grouping(.never))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let terminal = model.terminals[entry.identity] {
                        Text(terminal)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Text("\(String(format: "%.1f", entry.cpuPercent))% cpu   \(formatMB(entry.rssKB))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let reason = entry.flagReason {
                    Text(reason.caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if entry.isActive {
                Button(action: { model.requestKill(entry) }) {
                    Image(systemName: "xmark.circle")
                }
                .buttonStyle(.plain)
                .help("Kill process")
            }
            Button(action: { model.toggleWhitelist(key) }) {
                Image(systemName: isWhitelisted ? "shield.lefthalf.fill" : "shield")
            }
            .buttonStyle(.plain)
            .help(isWhitelisted ? "Remove from whitelist" : "Add to whitelist")
            Button("Acknowledge") { model.acknowledge(entry.identity) }
                .controlSize(.small)
                .help("Hide this process until it recovers")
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

    // MARK: - History

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("History")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
            if model.history.isEmpty {
                Text("No events yet")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(
                            Array(model.history.prefix(Self.historyPreviewCount).enumerated()),
                            id: \.offset
                        ) { _, entry in
                            historyRow(entry)
                        }
                        if model.history.count > Self.historyPreviewCount {
                            Text("+\(model.history.count - Self.historyPreviewCount) older events")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 110)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func historyRow(_ entry: EventLog.Entry) -> some View {
        HStack(spacing: 8) {
            Text(Self.timeFormatter.string(from: entry.at))
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Text(Self.kindLabel(entry.kind))
                .font(.caption)
                .fontWeight(.medium)
            if let detail = entry.detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }

    private static func kindLabel(_ kind: EventLog.Kind) -> String {
        switch kind {
        case .flag: return "flagged"
        case .unflag: return "cleared below threshold"
        case .killRequested: return "kill requested"
        case .killConfirmed: return "kill confirmed"
        case .killDone: return "killed"
        case .killFailed: return "kill failed"
        case .whitelistAdded: return "whitelisted"
        case .whitelistRemoved: return "whitelist removed"
        case .acknowledged: return "acknowledged"
        case .cleared: return "list cleared"
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 20) {
            Toggle("Sticky retention", isOn: Binding(
                get: { model.stickyEnabled },
                set: { model.setStickyEnabled($0) }
            ))
            Toggle("Open at login", isOn: Binding(
                get: { model.launchAtLogin },
                set: { model.setLaunchAtLogin($0) }
            ))
            Spacer()
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

#Preview {
    OffenderListView(model: AppModel())
}
