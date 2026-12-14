public struct ProcessContext: Sendable {
    public let parent: ProcessSnapshot?
    public let parentPID: Int
    public let terminal: String?
    public let children: [ProcessSnapshot]

    public init?(identity: String, snapshots: [ProcessSnapshot]) {
        guard let process = snapshots.first(where: { $0.identityKey == identity }),
              !process.startedAt.isEmpty else { return nil }
        parentPID = process.ppid
        parent = snapshots.first { $0.pid == process.ppid }
        terminal = process.terminal
        children = snapshots.filter { $0.ppid == process.pid }
    }
}
