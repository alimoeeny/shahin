import AppKit
import SwiftUI
import ProcWatchCore

/// Window content: the live (and sticky-retained) offender list.
/// Active rows render fully; resolved rows are dimmed with a "resolved" tag.
struct OffenderListView: View {
    @ObservedObject var model: AppModel
    @Environment(\.colorScheme) private var colorScheme

    static let minimumSize = CGSize(width: 480, height: 300)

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
                .accessibilityLabel("Clear retained entries")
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
        .frame(minWidth: Self.minimumSize.width, maxWidth: .infinity,
               minHeight: Self.minimumSize.height, maxHeight: .infinity)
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

        let presentation = OffenderRowPresentation(entry: entry)

        return HStack(alignment: .top, spacing: 12) {
            HStack(spacing: 4) {
                ForEach(presentation.icons, id: \.self) { resource in
                    Image(systemName: resource.symbolName)
                        .font(.title)
                        .foregroundStyle(reasonColor(resource, isActive: entry.isActive))
                        .help(resource.reasonLabel)
                        .accessibilityLabel(Text(resource.reasonLabel))
                }
            }
            .fixedSize()

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 12) {
                    Text(entry.command)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(entry.isActive ? .primary : .secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(entry.command)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    rowActions(entry, key: key, isWhitelisted: isWhitelisted)
                        .fixedSize()
                }
                HStack(spacing: 6) {
                    Text("PID \(entry.pid, format: .number.grouping(.never))")
                        .fixedSize()
                    if let terminal = model.terminals[entry.identity] {
                        Text(terminal)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(terminal)
                    }
                    Spacer(minLength: 0)
                    tagView(entry: entry, isWhitelisted: isWhitelisted)
                        .fixedSize()
                }
                .font(.callout)
                .foregroundStyle(.secondary)

                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    ForEach(presentation.measurements) { measurement in
                        if measurement.isFlagged {
                            Text(measurement.text)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(reasonColor(measurement.resource, isActive: entry.isActive))
                        } else {
                            Text(measurement.text)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                if let failure = entry.killFailure {
                    Text("Kill failed: \(failure.reason.message)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func rowActions(_ entry: StickyRetention.Entry, key: String, isWhitelisted: Bool) -> some View {
        let whitelistLabel = isWhitelisted ? WhitelistManager.removeLabel(for: key) : WhitelistManager.addLabel(for: key)
        return HStack(spacing: 12) {
            if entry.isActive {
                Button(action: { model.requestKill(entry) }) {
                    Image(systemName: "xmark.circle")
                }
                .buttonStyle(.plain)
                .help("Kill process")
                .accessibilityLabel("Kill \(entry.command), PID \(entry.pid, format: .number.grouping(.never))")
            }
            Button(action: { model.toggleWhitelist(key) }) {
                Image(systemName: isWhitelisted ? "shield.lefthalf.fill" : "shield")
            }
            .buttonStyle(.plain)
            .help(whitelistLabel)
            .accessibilityLabel(Text(whitelistLabel))
            Button("Acknowledge") { model.acknowledge(entry.identity) }
                .controlSize(.small)
                .help("Hide this process until it recovers")
        }
    }

    private func reasonColor(_ resource: OffenderRowPresentation.Resource, isActive: Bool) -> Color {
        let ink: Color
        switch resource {
        case .cpu:
            // Use a deeper signal orange for text on light list backgrounds.
            ink = colorScheme == .dark ? Color(red: 1, green: 0.62, blue: 0.22)
                : Color(red: 0.55, green: 0.21, blue: 0)
        case .memory:
            ink = readableTint(.systemPurple)
        }
        // Dim just the reason ink, not the secondary text or the controls.
        return ink.opacity(isActive ? 1 : 0.9)
    }

    private func readableTint(_ systemColor: NSColor) -> Color {
        let dark = colorScheme == .dark
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        var ink = systemColor
        appearance?.performAsCurrentDrawingAppearance {
            ink = systemColor.blended(withFraction: dark ? 0.35 : 0.45, of: dark ? .white : .black)
                ?? systemColor
        }
        return Color(nsColor: ink)
    }

    private func tagView(entry: StickyRetention.Entry, isWhitelisted: Bool) -> some View {
        HStack(spacing: 4) {
            if isWhitelisted {
                tag("whitelisted", color: .secondary)
            }
            if let resolvedAt = entry.resolvedAt {
                tag("resolved", color: readableTint(.systemBlue))
                TimelineView(.periodic(from: resolvedAt, by: 1)) { context in
                    Text(entry.resolutionAge(at: context.date) ?? "")
                }
            }
        }
    }

    private func tag(_ label: String, color: Color) -> some View {
        Text(label)
            .font(.callout)
            .fontWeight(.medium)
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.15))
            .clipShape(Capsule())
    }

    // MARK: - History

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("History")
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
            if model.history.isEmpty {
                Text("No events yet")
                    .foregroundStyle(.secondary)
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
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 110)
            }
        }
        .font(.callout)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private func historyRow(_ entry: EventLog.Entry) -> some View {
        HStack(spacing: 8) {
            Text(Self.timeFormatter.string(from: entry.at))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Text(Self.kindLabel(entry.kind))
                .fontWeight(.medium)
            if let detail = entry.detail {
                Text(detail)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(detail)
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
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 20) {
                Toggle("Sticky retention", isOn: Binding(
                    get: { model.stickyEnabled },
                    set: { model.setStickyEnabled($0) }
                ))
                Toggle("Open at login", isOn: Binding(
                    get: { model.launchAtLogin.isOn },
                    set: { model.setLaunchAtLogin($0) }
                ))
                .disabled(model.launchAtLogin.needsApproval)
                Spacer()
                Button("Whitelist (\(model.whitelist.count))") {
                    model.isWhitelistPresented.toggle()
                }
                .help("See and manage every whitelisted program")
                .popover(isPresented: $model.isWhitelistPresented, arrowEdge: .bottom) {
                    WhitelistListView(model: model)
                }
            }
            if let notice = model.launchAtLogin.notice {
                HStack(spacing: 8) {
                    Text(notice.message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if model.launchAtLogin.needsApproval {
                        Button("Open Login Items…", action: model.openLoginItemsSettings)
                    }
                }
            }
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
