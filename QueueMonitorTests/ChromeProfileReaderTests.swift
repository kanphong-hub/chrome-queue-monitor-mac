import XCTest
@testable import QueueMonitor

final class ChromeProfileReaderTests: XCTestCase {

    private let localState = """
    {
      "browser": { "enabled_labs_experiments": [] },
      "profile": {
        "info_cache": {
          "Default":    { "name": "Kanphong",  "is_using_default_name": false },
          "Profile 2":  { "name": "ตั๋ว 01" },
          "Profile 10": { "name": "ticket 10" },
          "Profile 3":  { "name": "" }
        },
        "last_used": "Profile 2",
        "profiles_created": 4
      }
    }
    """

    func testParsesEveryProfile() {
        let profiles = ChromeProfileReader.parse(Data(localState.utf8))
        XCTAssertEqual(profiles.count, 4)
        XCTAssertEqual(profiles.first?.directory, "Default")
        XCTAssertEqual(profiles.first?.name, "Kanphong")
    }

    /// "Profile 2" before "Profile 10". Plain string order puts 10 first, which
    /// makes a long profile list unreadable.
    func testSortsNumericallyNotAlphabetically() {
        let profiles = ChromeProfileReader.parse(Data(localState.utf8))
        XCTAssertEqual(profiles.map(\.directory), ["Default", "Profile 2", "Profile 3", "Profile 10"])
    }

    func testThaiNamesSurviveIntact() {
        let profiles = ChromeProfileReader.parse(Data(localState.utf8))
        XCTAssertEqual(profiles.first { $0.directory == "Profile 2" }?.name, "ตั๋ว 01")
    }

    func testAProfileWithNoNameFallsBackToItsFolder() {
        let profiles = ChromeProfileReader.parse(Data(localState.utf8))
        let p = profiles.first { $0.directory == "Profile 3" }
        XCTAssertEqual(p?.name, "")
        XCTAssertEqual(p?.display, "Profile 3")
    }

    func testGarbageInputGivesAnEmptyListNotACrash() {
        XCTAssertTrue(ChromeProfileReader.parse(Data("not json".utf8)).isEmpty)
        XCTAssertTrue(ChromeProfileReader.parse(Data()).isEmpty)
        XCTAssertTrue(ChromeProfileReader.parse(Data("{}".utf8)).isEmpty)
        XCTAssertTrue(ChromeProfileReader.parse(Data(#"{"profile":{}}"#.utf8)).isEmpty)
    }

    func testMissingFileGivesAnEmptyList() {
        let nowhere = URL(fileURLWithPath: "/tmp/definitely-not-here-\(UUID().uuidString)")
        XCTAssertTrue(ChromeProfileReader.load(from: nowhere).isEmpty)
    }

    func testNaturalOrderHelper() {
        XCTAssertTrue(ChromeProfileReader.naturalLess("Profile 2", "Profile 10"))
        XCTAssertFalse(ChromeProfileReader.naturalLess("Profile 10", "Profile 2"))
        XCTAssertTrue(ChromeProfileReader.naturalLess("Default", "Profile 1"))
        XCTAssertFalse(ChromeProfileReader.naturalLess("Profile 1", "Default"))
    }
}
