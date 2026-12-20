import Foundation

/// User settings persisted across launches (whitelist + sticky retention).
/// Stored as JSON `Data` under a versioned UserDefaults key so the format can
/// change later: bump `currentVersion` and add a case to `decode`.
public struct PersistedSettings: Equatable {
    public static let currentVersion = 1
    /// UserDefaults key; the version is part of the key so old builds never misread new data.
    public static let defaultsKey = "procwatch.settings.v1"

    public var whitelist: Set<String>
    public var stickyEnabled: Bool

    public init(whitelist: Set<String> = [], stickyEnabled: Bool = true) {
        self.whitelist = whitelist
        self.stickyEnabled = stickyEnabled
    }

    private struct Envelope: Codable {
        var version: Int
        var whitelist: [String]?
        var stickyEnabled: Bool?
    }

    public func encode() -> Data {
        let env = Envelope(version: Self.currentVersion, whitelist: whitelist.sorted(), stickyEnabled: stickyEnabled)
        return (try? JSONEncoder().encode(env)) ?? Data()
    }

    /// Never fails: missing/corrupt/unknown-future data yields defaults, and
    /// missing fields fall back to defaults individually.
    public static func decode(_ data: Data?) -> PersistedSettings {
        guard let data, let env = try? JSONDecoder().decode(Envelope.self, from: data) else {
            return PersistedSettings()
        }
        switch env.version {
        case 1:
            return PersistedSettings(whitelist: Set(env.whitelist ?? []), stickyEnabled: env.stickyEnabled ?? true)
        default:
            // Unknown (future or invalid) version: don't guess, use defaults.
            return PersistedSettings()
        }
    }
}
