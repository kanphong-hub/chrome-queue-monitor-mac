import XCTest
@testable import QueueMonitor

final class ChromeLauncherTests: XCTestCase {

    func testProfileDirectoryIsPassedExactly() {
        let args = ChromeLauncher.arguments(profileDirectory: "Profile 3",
                                            url: "https://example.com",
                                            keepLogins: true)
        XCTAssertEqual(args.first, "--profile-directory=Profile 3")
    }

    func testTheURLIsAlwaysLast() {
        let args = ChromeLauncher.arguments(profileDirectory: "Default",
                                            url: "https://www.thaiticketmajor.com/",
                                            keepLogins: true)
        XCTAssertEqual(args.last, "https://www.thaiticketmajor.com/")
    }

    func testKeepLoginsOnMeansNoIncognito() {
        let args = ChromeLauncher.arguments(profileDirectory: "Default",
                                            url: "https://example.com",
                                            keepLogins: true)
        XCTAssertFalse(args.contains("--incognito"))
    }

    func testKeepLoginsOffMeansIncognito() {
        let args = ChromeLauncher.arguments(profileDirectory: "Default",
                                            url: "https://example.com",
                                            keepLogins: false)
        XCTAssertTrue(args.contains("--incognito"))
    }

    /// Without these three, a covered window's renderer is throttled and its
    /// queue page polls late — which on a stacked screen is every window but one.
    func testTheRenderingFlagsAreAlwaysPresent() {
        let args = ChromeLauncher.arguments(profileDirectory: "Default",
                                            url: "https://example.com",
                                            keepLogins: true)
        for flag in ChromeLauncher.renderingFlags {
            XCTAssertTrue(args.contains(flag), "missing \(flag)")
        }
        XCTAssertTrue(args.contains("--new-window"))
    }

    /// No automation-masking or fingerprint flags. This test is the guard rail:
    /// if someone adds one later, it fails here.
    func testNoAntiDetectionFlags() {
        let args = ChromeLauncher.arguments(profileDirectory: "Default",
                                            url: "https://example.com",
                                            keepLogins: true)
        let banned = ["--disable-blink-features=AutomationControlled",
                      "--user-agent", "--proxy-server", "--remote-debugging-port",
                      "--disable-web-security", "--headless"]
        for flag in banned {
            XCTAssertFalse(args.contains { $0.hasPrefix(flag) }, "\(flag) must never be used")
        }
    }

    func testAnEmptyURLIsSimplyOmitted() {
        let args = ChromeLauncher.arguments(profileDirectory: "Default",
                                            url: "   ",
                                            keepLogins: true)
        XCTAssertEqual(args.last, "--new-window")
    }
}
