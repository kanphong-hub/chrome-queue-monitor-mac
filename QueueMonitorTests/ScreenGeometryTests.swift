import XCTest
import CoreGraphics
@testable import QueueMonitor

/// The y-flip is one line of arithmetic and the single easiest way to ship a
/// tiling bug. These tests are the contract.
final class ScreenGeometryTests: XCTestCase {

    /// The MacBook Air 13" M3 at its default scaled resolution.
    private let primaryHeight: CGFloat = 982

    func testTopLeftWindowInCGIsBottomOfTheRangeInAppKit() {
        // A 600-tall window sitting at the very top of the screen:
        // CG y = 0, AppKit y = 982 - 0 - 600 = 382
        let cg = CGRect(x: 100, y: 0, width: 800, height: 600)
        let appKit = ScreenGeometry.flip(cg, primaryHeight: primaryHeight)
        XCTAssertEqual(appKit.origin.y, 382)
        XCTAssertEqual(appKit.origin.x, 100, "x never changes")
        XCTAssertEqual(appKit.size, cg.size, "size never changes")
    }

    func testFlippingTwiceReturnsTheOriginal() {
        let rects = [
            CGRect(x: 0, y: 0, width: 1512, height: 982),
            CGRect(x: 37, y: 411, width: 514, height: 300),
            CGRect(x: -200, y: 900, width: 400, height: 80)
        ]
        for r in rects {
            let back = ScreenGeometry.flip(
                ScreenGeometry.flip(r, primaryHeight: primaryHeight),
                primaryHeight: primaryHeight
            )
            XCTAssertEqual(back, r, "flip must be its own inverse for \(r)")
        }
    }

    func testAFullHeightWindowFlipsToZero() {
        let cg = CGRect(x: 0, y: 0, width: 1512, height: primaryHeight)
        XCTAssertEqual(ScreenGeometry.flip(cg, primaryHeight: primaryHeight).origin.y, 0)
    }

    func testFlipYForABarePoint() {
        XCTAssertEqual(ScreenGeometry.flipY(0, height: 0, primaryHeight: primaryHeight), 982)
        XCTAssertEqual(ScreenGeometry.flipY(982, height: 0, primaryHeight: primaryHeight), 0)
    }

    // MARK: clamp

    func testClampLeavesAnAlreadyInsideRectAlone() {
        let area = CGRect(x: 0, y: 25, width: 1512, height: 950)
        let r = CGRect(x: 100, y: 100, width: 400, height: 300)
        XCTAssertEqual(ScreenGeometry.clamp(r, into: area), r)
    }

    func testClampPullsARectBackFromOffTheRightEdge() {
        let area = CGRect(x: 0, y: 25, width: 1512, height: 950)
        let r = CGRect(x: 1400, y: 100, width: 400, height: 300)
        let c = ScreenGeometry.clamp(r, into: area)
        XCTAssertEqual(c.maxX, area.maxX)
        XCTAssertEqual(c.size, r.size, "clamping moves, it does not shrink, when the size fits")
    }

    func testClampPullsARectBackFromAboveTheMenuBar() {
        let area = CGRect(x: 0, y: 25, width: 1512, height: 950)
        let r = CGRect(x: 100, y: 0, width: 400, height: 300)
        XCTAssertEqual(ScreenGeometry.clamp(r, into: area).origin.y, 25)
    }

    /// macOS will not let a window be parked off-screen the way Windows will,
    /// so a layout that asks for something bigger than the screen must be
    /// shrunk, not silently ignored.
    func testClampShrinksARectTooBigToFit() {
        let area = CGRect(x: 0, y: 25, width: 1512, height: 950)
        let r = CGRect(x: -50, y: 0, width: 2000, height: 1200)
        let c = ScreenGeometry.clamp(r, into: area)
        XCTAssertEqual(c, area)
    }
}
