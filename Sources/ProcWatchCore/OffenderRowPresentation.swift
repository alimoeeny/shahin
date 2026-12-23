import Foundation

/// The measurements to show on an offender row, in reading order.
/// Retained rows use the same reason and last flagged readings as live rows.
public struct OffenderRowPresentation: Equatable, Sendable {
    public enum Resource: String, Hashable, Sendable {
        case cpu, memory

        public var symbolName: String {
            switch self {
            case .cpu: return "cpu"
            case .memory: return "memorychip"
            }
        }

        public var reasonLabel: String {
            switch self {
            case .cpu: return "High CPU"
            case .memory: return "High memory"
            }
        }
    }

    public struct Measurement: Equatable, Identifiable, Sendable {
        public let resource: Resource
        public let text: String
        public let isFlagged: Bool

        public var id: Resource { resource }
    }

    public let measurements: [Measurement]
    public var icons: [Resource] {
        measurements.filter(\.isFlagged).map(\.resource)
    }

    public init(entry: StickyRetention.Entry) {
        let cpu = Measurement(resource: .cpu,
                              text: Self.formatCPU(entry.cpuPercent),
                              isFlagged: entry.flagReason == .cpu || entry.flagReason == .cpuAndMemory)
        let memory = Measurement(resource: .memory,
                                 text: Self.formatMemory(entry.rssKB),
                                 isFlagged: entry.flagReason == .memory || entry.flagReason == .cpuAndMemory)
        measurements = memory.isFlagged && !cpu.isFlagged ? [memory, cpu] : [cpu, memory]
    }

    private static func formatCPU(_ percent: Double) -> String {
        let number = percent.formatted(.number.grouping(.never).precision(.fractionLength(0...1)))
        return "\(number)% CPU"
    }

    private static func formatMemory(_ rssKB: Int) -> String {
        let kbPerGB = 1024 * 1024
        let useGB = rssKB >= kbPerGB
        let amount = Double(rssKB) / Double(useGB ? kbPerGB : 1024)
        let number = amount.formatted(.number.grouping(.never).precision(.fractionLength(0...1)))
        return "\(number) \(useGB ? "GB" : "MB") memory"
    }
}
