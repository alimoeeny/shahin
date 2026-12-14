import Darwin
import ProcWatchCore
import SwiftUI

struct ProcessDetailsControl: View {
    let entry: StickyRetention.Entry
    let terminal: String?

    @State private var expanded = false
    @State private var pane: (terminal: String, name: String)?

    private var liveTerminal: String? { entry.isActive ? terminal : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let pane, pane.terminal == liveTerminal {
                Text("tmux: \(pane.name)")
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Button {
                expanded.toggle()
            } label: {
                Label(expanded ? "Hide process details" : "Show process details",
                      systemImage: expanded ? "chevron.down" : "chevron.right")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            if expanded {
                ProcessDetailsView(identity: entry.identity, pid: entry.pid)
            }
        }
        .font(.caption)
        .task(id: liveTerminal) {
            pane = nil
            guard let terminal = liveTerminal else { return }
            let name = await Task.detached { TmuxPane.lookup(terminal: terminal) }.value
            guard !Task.isCancelled, let name else { return }
            pane = (terminal, name)
        }
    }
}

private struct ProcessDetailsView: View {
    let identity: String
    let pid: Int

    @State private var context: ProcessContext?
    @State private var directory: String?
    @State private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let context {
                if let parent = context.parent {
                    Text("Parent: \(parent.command) (PID \(parent.pid, format: .number.grouping(.never)))")
                } else if context.parentPID > 0 {
                    Text("Parent: PID \(context.parentPID, format: .number.grouping(.never))")
                }
                Text("Terminal: \(context.terminal ?? "None")")
                Text("Working directory: \(directory ?? "Unavailable")")
                if context.children.isEmpty {
                    Text("No child processes")
                } else {
                    Text("Child processes")
                    ForEach(context.children, id: \.identityKey) { child in
                        Text("\(child.command) (PID \(child.pid, format: .number.grouping(.never)))")
                    }
                }
            } else {
                Text(loaded ? "Process details unavailable" : "Loading process details…")
            }
        }
        .foregroundStyle(.secondary)
        .textSelection(.enabled)
        .task {
            let (result, cwd) = await Task.detached { [identity, pid] in
                // Read the directory before checking that the PID still has the expected start time.
                let cwd = Self.workingDirectory(pid: pid)
                let snapshots = (try? MetricsCollector().collect()) ?? []
                return (ProcessContext(identity: identity, snapshots: snapshots), cwd)
            }.value
            guard !Task.isCancelled else { return }
            context = result
            directory = result == nil ? nil : cwd
            loaded = true
        }
    }

    nonisolated private static func workingDirectory(pid: Int) -> String? {
        guard let pid = Int32(exactly: pid), pid > 0 else { return nil }
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return withUnsafeBytes(of: info.pvi_cdir.vip_path) { bytes in
            let path = bytes.prefix { $0 != 0 }
            return path.isEmpty ? nil : String(decoding: path, as: UTF8.self)
        }
    }
}
