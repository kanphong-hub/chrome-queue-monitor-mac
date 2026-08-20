import XCTest
import CoreGraphics
@testable import QueueMonitor

/// Locks the rules that decide which window-server entries are queue windows.
/// This is the only part of enumeration a machine with no Mac, no Chrome and no
/// granted permissions can actually prove — so it is worth proving properly.
final class WindowFilterTests: XCTestCase {

    private func raw(id: CGWindowID = 42,
                     title: String? = "กำลังรอคิว | ThaiTicketMajor",
                     owner: String? = "Google Chrome",
                     pid: pid_t = 501,
                     layer: Int = 0,
                     onScreen: Bool = true,
                     width: CGFloat = 800,
                     height: CGFloat = 600) -> RawWindowInfo {
        RawWindowInfo(windowID: id,
                      title: title,
                      ownerName: owner,
                      pid: pid,
                      layer: layer,
                      isOnScreen: onScreen,
                      frame: CGRect(x: 0, y: 0, width: width, height: height))
    }

    func testAcceptsARealChromeWindow() {
        let w = WindowFilter.chromeWindow(from: raw())
        XCTAssertNotNil(w)
        XCTAssertEqual(w?.id, 42)
        XCTAssertEqual(w?.pid, 501)
        XCTAssertEqual(w?.title, "กำลังรอคิว | ThaiTicketMajor")
        XCTAssertEqual(w?.bounds.width, 800)
        XCTAssertEqual(w?.hasTitle, true)
    }

    func testAcceptsEveryChromeChannel() {
        for name in ["Google Chrome", "Google Chrome Beta",
                     "Google Chrome Canary", "Google Chrome Dev", "Chromium"] {
            XCTAssertNotNil(WindowFilter.chromeWindow(from: raw(owner: name)),
                            "\(name) should be accepted")
        }
    }

    func testRejectsOtherApps() {
        XCTAssertNil(WindowFilter.chromeWindow(from: raw(owner: "Safari")))
        XCTAssertNil(WindowFilter.chromeWindow(from: raw(owner: "Finder")))
        XCTAssertNil(WindowFilter.chromeWindow(from: raw(owner: nil)))
    }

    func testRejectsNonZeroLayer() {
        // Chrome's tooltips, autofill popups and tab-drag ghost live above layer 0.
        XCTAssertNil(WindowFilter.chromeWindow(from: raw(layer: 3)))
        XCTAssertNil(WindowFilter.chromeWindow(from: raw(layer: 25)))
    }

    func testRejectsOffScreen() {
        XCTAssertNil(WindowFilter.chromeWindow(from: raw(onScreen: false)))
    }

    func testRejectsTinyHelperWindows() {
        XCTAssertNil(WindowFilter.chromeWindow(from: raw(width: 40, height: 20)))
        XCTAssertNil(WindowFilter.chromeWindow(from: raw(width: 800, height: 30)))
        XCTAssertNil(WindowFilter.chromeWindow(from: raw(width: 100, height: 600)))
    }

    func testBoundarySizeIsAccepted() {
        let w = WindowFilter.chromeWindow(from: raw(width: WindowFilter.minWidth,
                                                    height: WindowFilter.minHeight))
        XCTAssertNotNil(w, "a window exactly at the minimum is still a window")
    }

    /// A missing title is NOT a reason to drop the window — it is the signal
    /// that Screen Recording has not taken effect, and the UI must be able to
    /// say so. Dropping it here would make a missing permission look like
    /// "Chrome is closed".
    func testMissingTitleKeepsTheWindowWithAnEmptyTitle() {
        let w = WindowFilter.chromeWindow(from: raw(title: nil))
        XCTAssertNotNil(w)
        XCTAssertEqual(w?.title, "")
        XCTAssertEqual(w?.hasTitle, false)
    }

    func testBatchIsFilteredAndSortedByWindowID() {
        let batch = [
            raw(id: 30),
            raw(id: 10),
            raw(id: 20, owner: "Safari"),   // dropped
            raw(id: 5),
            raw(id: 7, layer: 25)           // dropped
        ]
        let result = WindowFilter.chromeWindows(from: batch)
        XCTAssertEqual(result.map(\.id), [5, 10, 30])
    }

    func testEmptyBatchGivesEmptyList() {
        XCTAssertTrue(WindowFilter.chromeWindows(from: []).isEmpty)
    }
}
