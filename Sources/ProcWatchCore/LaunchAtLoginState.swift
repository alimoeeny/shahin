/// Presentation policy for the OS-owned login item. Registration requests never
/// set the switch directly; only the status read back from the OS does.
public struct LaunchAtLoginState: Equatable {
    public enum Status: Equatable {
        case notRegistered, enabled, requiresApproval, notFound, unknown
    }

    public enum Notice: Equatable {
        case approvalRequired, unavailable, statusUnknown, enableFailed, disableFailed

        public var message: String {
            switch self {
            case .approvalRequired: return "Approve procwatch in Login Items to open it at login."
            case .unavailable: return "macOS couldn’t find procwatch’s login item."
            case .statusUnknown: return "Couldn’t check whether procwatch opens at login."
            case .enableFailed: return "Couldn’t turn on Open at login."
            case .disableFailed: return "Couldn’t turn off Open at login."
            }
        }
    }

    public private(set) var status: Status
    private var failure: Notice?

    public init(status: Status = .unknown) {
        self.status = status
    }

    public var isOn: Bool { status == .enabled }
    public var needsApproval: Bool { status == .requiresApproval }

    public var notice: Notice? {
        if needsApproval { return .approvalRequired }
        if let failure { return failure }
        switch status {
        case .notFound: return .unavailable
        case .unknown: return .statusUnknown
        default: return nil
        }
    }

    public mutating func refresh(_ status: Status) {
        // Keep an actionable failure on reopen if nothing has changed.
        if self.status != status { failure = nil }
        self.status = status
    }

    public mutating func finishRequest(enabling: Bool, actualStatus: Status) {
        refresh(actualStatus)
        failure = nil
        if enabling && actualStatus == .notRegistered { failure = .enableFailed }
        if !enabling && isOn { failure = .disableFailed }
    }
}
