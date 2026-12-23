import XCTest
import ProcWatchCore

final class LaunchAtLoginStateTests: XCTestCase {
    func testRefreshReflectsExternalChanges() {
        var state = LaunchAtLoginState(status: .notRegistered)
        XCTAssertFalse(state.isOn)
        XCTAssertNil(state.notice)

        state.refresh(.enabled)
        XCTAssertTrue(state.isOn)
        XCTAssertNil(state.notice)

        state.refresh(.requiresApproval)
        XCTAssertFalse(state.isOn)
        XCTAssertTrue(state.needsApproval)
        XCTAssertEqual(state.notice, .approvalRequired)

        state.refresh(.notRegistered)
        XCTAssertFalse(state.needsApproval)
        XCTAssertNil(state.notice)
    }

    func testSuccessfulEnableAndDisableUseReadback() {
        var state = LaunchAtLoginState(status: .notRegistered)
        state.finishRequest(enabling: true, actualStatus: .enabled)
        XCTAssertTrue(state.isOn)
        XCTAssertNil(state.notice)
        state.finishRequest(enabling: false, actualStatus: .notRegistered)
        XCTAssertFalse(state.isOn)
        XCTAssertNil(state.notice)
    }

    func testFailedEnableStaysOffAndPersistsUntilStatusChanges() {
        var state = LaunchAtLoginState(status: .notRegistered)
        state.finishRequest(enabling: true, actualStatus: .notRegistered)
        XCTAssertFalse(state.isOn)
        XCTAssertEqual(state.notice, .enableFailed)
        state.refresh(.notRegistered)
        XCTAssertEqual(state.notice, .enableFailed)
        state.refresh(.enabled)
        XCTAssertTrue(state.isOn)
        XCTAssertNil(state.notice)
    }

    func testFailedDisableStaysOnAndRetryClearsFailure() {
        var state = LaunchAtLoginState(status: .enabled)
        state.finishRequest(enabling: false, actualStatus: .enabled)
        XCTAssertTrue(state.isOn)
        XCTAssertEqual(state.notice, .disableFailed)
        state.finishRequest(enabling: false, actualStatus: .notRegistered)
        XCTAssertFalse(state.isOn)
        XCTAssertNil(state.notice)
    }

    func testApprovalAfterEnableIsNotAGenericFailure() {
        var state = LaunchAtLoginState(status: .notRegistered)
        state.finishRequest(enabling: true, actualStatus: .requiresApproval)
        XCTAssertFalse(state.isOn)
        XCTAssertTrue(state.needsApproval)
        XCTAssertEqual(state.notice, .approvalRequired)
        state.refresh(.enabled)
        XCTAssertFalse(state.needsApproval)
        XCTAssertNil(state.notice)
    }

    func testUnavailableAndUnknownAreNotPresentedAsQuietlyOff() {
        var state = LaunchAtLoginState()
        XCTAssertFalse(state.isOn)
        XCTAssertEqual(state.notice, .statusUnknown)
        state.finishRequest(enabling: true, actualStatus: .notFound)
        XCTAssertFalse(state.isOn)
        XCTAssertFalse(state.needsApproval)
        XCTAssertEqual(state.notice, .unavailable)
    }
}
