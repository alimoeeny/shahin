/// Which metrics met the sustained window criterion for an offender.
public enum FlagReason: Equatable, Sendable {
    case cpu
    case memory
    case cpuAndMemory

    init?(cpu: Bool, memory: Bool) {
        switch (cpu, memory) {
        case (true, false): self = .cpu
        case (false, true): self = .memory
        case (true, true): self = .cpuAndMemory
        case (false, false): return nil
        }
    }

    public var caption: String {
        switch self {
        case .cpu: return "high CPU"
        case .memory: return "high memory"
        case .cpuAndMemory: return "high CPU and high memory"
        }
    }
}
