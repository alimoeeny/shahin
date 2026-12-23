import Foundation
import XCTest
@testable import ProcWatchCore

final class AppDetectionSettingsTests: XCTestCase {
    func testAppOnlyDefaultAndOverride() throws {
        let suite = "AppDetectionSettingsTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let config = AppDetectionSettings.config(defaults: defaults)
        XCTAssertEqual(config.memoryThresholdKB, 4_194_304)
        XCTAssertNil(WindowTracker.Config().memoryThresholdKB)
        XCTAssertEqual(config.cpuThreshold, 90)
        XCTAssertEqual(config.windowSeconds, 180)
        XCTAssertEqual(config.fraction, 0.9)

        defaults.set(131_072, forKey: AppDetectionSettings.memoryLimitKey)
        XCTAssertEqual(AppDetectionSettings.config(defaults: defaults).memoryThresholdKB, 131_072)
    }

    func testInvalidStoredLimitsFallBackToDefault() throws {
        let suite = "AppDetectionSettingsTests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        for invalid: Any in [0, -1, true, 12.5, "131072", "not a limit", NSNumber(value: UInt64.max)] {
            defaults.set(invalid, forKey: AppDetectionSettings.memoryLimitKey)
            XCTAssertEqual(AppDetectionSettings.config(defaults: defaults).memoryThresholdKB, 4_194_304,
                           "Unexpected config for \(invalid)")
        }
    }
}
