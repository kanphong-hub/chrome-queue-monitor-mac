import XCTest
@testable import QueueMonitor

final class SettingsTests: XCTestCase {

    private var dir: URL!

    override func setUpWithError() throws {
        dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("QueueMonitorTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let dir { try? FileManager.default.removeItem(at: dir) }
    }

    func testSaveThenLoadRoundTrips() throws {
        let store = SettingsStore(directory: dir)
        var s = AppSettings()
        s.profileNames = ["Profile 3", "Profile 7", "โปรไฟล์ ๑"]
        s.freeRamFloorMB = 1500
        s.keepLogins = false
        s.arrangeMode = "rl"
        try store.save(s)

        XCTAssertEqual(SettingsStore(directory: dir).load(), s)
    }

    func testMissingFileGivesDefaultsNotACrash() {
        XCTAssertEqual(SettingsStore(directory: dir).load(), AppSettings())
    }

    func testCorruptFileGivesDefaultsNotACrash() throws {
        let store = SettingsStore(directory: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("this is not json {{{".utf8).write(to: store.fileURL)
        XCTAssertEqual(store.load(), AppSettings())
    }

    /// The important one. A settings file written by an older build is missing
    /// keys the current build knows about. Every absent key must fall back to
    /// its default while the PRESENT keys are still honoured — decoding must
    /// never fail whole-file and quietly reset everything.
    func testPartialJSONKeepsPresentKeysAndDefaultsTheRest() throws {
        let store = SettingsStore(directory: dir)
        let json = #"{"arrangeMode":"lr","freeRamFloorMB":900}"#
        try Data(json.utf8).write(to: store.fileURL)

        let loaded = store.load()
        XCTAssertEqual(loaded.arrangeMode, "lr")
        XCTAssertEqual(loaded.freeRamFloorMB, 900)
        XCTAssertEqual(loaded.keepLogins, AppSettings().keepLogins)
        XCTAssertEqual(loaded.pollIntervalSeconds, AppSettings().pollIntervalSeconds)
        XCTAssertEqual(loaded.queueURL, AppSettings().queueURL)
    }

    func testEmptyObjectDecodesToPureDefaults() throws {
        let store = SettingsStore(directory: dir)
        try Data("{}".utf8).write(to: store.fileURL)
        XCTAssertEqual(store.load(), AppSettings())
    }

    func testSaveCreatesTheDirectoryIfItIsMissing() throws {
        let nested = dir.appendingPathComponent("a/b/c", isDirectory: true)
        let store = SettingsStore(directory: nested)
        try store.save(AppSettings())
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.fileURL.path))
    }

    /// Defaults are sized for an 8 GB MacBook Air, not the 16 GB Windows
    /// laptop. If someone raises these, it should be a deliberate act.
    func testDefaultsAreTunedForTheEightGigabyteMac() {
        let d = AppSettings()
        XCTAssertGreaterThanOrEqual(d.freeRamFloorMB, 1000)
        XCTAssertEqual(d.pollIntervalSeconds, 1.0)
        XCTAssertTrue(d.profileNames.isEmpty)
    }
}
