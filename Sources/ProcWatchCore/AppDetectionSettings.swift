import CoreFoundation
import Foundation

/// Detection defaults for the menubar app only. CLI configuration is independent.
public enum AppDetectionSettings {
    public static let memoryLimitKey = "procwatch.memoryLimitKB"
    public static let defaultMemoryLimitKB = 4 * 1024 * 1024

    public static func config(defaults: UserDefaults) -> WindowTracker.Config {
        let stored = defaults.object(forKey: memoryLimitKey) as? NSNumber
        // Do not coerce booleans, strings, fractional values, or overflowing integers.
        let limit = stored.flatMap { number -> Int? in
            guard CFGetTypeID(number) != CFBooleanGetTypeID(),
                  let value = Int(number.stringValue), value > 0 else { return nil }
            return value
        }
        return WindowTracker.Config(memoryThresholdKB: limit ?? defaultMemoryLimitKB)
    }
}
