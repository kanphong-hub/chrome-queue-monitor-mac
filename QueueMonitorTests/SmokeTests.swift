import XCTest
@testable import QueueMonitor

/// Proves the test bundle loads the app module at all. If this fails, nothing
/// else in the suite means anything.
final class SmokeTests: XCTestCase {
    func testModuleLoads() {
        XCTAssertFalse(WindowFilter.chromeOwnerNames.isEmpty)
    }
}

/// Guards the CI-noise fix: while `xcodebuild test` runs, the app-hosted test
/// bundle launches the real app, and the scanner must NOT start its 1-second
/// ScreenCaptureKit poll on the runner. If this ever returns false, the poll is
/// live during tests again.
final class TestEnvironmentTests: XCTestCase {
    @MainActor
    func testScannerKnowsItIsRunningUnderXCTest() {
        XCTAssertTrue(WindowScanner.isRunningTests,
                      "XCTestConfigurationFilePath should be set while tests run")
    }
}
