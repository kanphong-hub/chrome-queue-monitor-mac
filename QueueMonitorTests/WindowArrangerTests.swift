import XCTest
import CoreGraphics
@testable import QueueMonitor

/// The layout maths is the biggest genuinely provable piece of this app, so it
/// gets the most tests. The Windows build's arrangement bug — 514 px windows on
/// a 1536 px screen giving two columns, with row 3 landing on top of row 2 —
/// is the specific failure these are written against.
final class WindowArrangerTests: XCTestCase {

    /// The MacBook Air 13" work area: 1512 x 982 minus the menu bar.
    private let area = CGRect(x: 0, y: 25, width: 1512, height: 950)

    private func assertInside(_ frames: [CGRect], _ area: CGRect,
                              file: StaticString = #filePath, line: UInt = #line) {
        for f in frames {
            XCTAssertGreaterThanOrEqual(f.minX, area.minX - 0.5, "left edge escaped", file: file, line: line)
            XCTAssertGreaterThanOrEqual(f.minY, area.minY - 0.5, "top edge escaped", file: file, line: line)
            XCTAssertLessThanOrEqual(f.maxX, area.maxX + 0.5, "right edge escaped", file: file, line: line)
            XCTAssertLessThanOrEqual(f.maxY, area.maxY + 0.5, "bottom edge escaped", file: file, line: line)
        }
    }

    // MARK: capacity

    func testCapacityOnTheRealScreen() {
        let cap = WindowArranger.capacity(area: area)
        // 1512/420 = 3.6 -> 3 columns; 950/300 = 3.16 -> 3 rows
        XCTAssertEqual(cap.cols, 3)
        XCTAssertEqual(cap.rows, 3)
        XCTAssertEqual(cap.perPage, 9)
    }

    func testCapacityNeverGoesBelowOne() {
        let tiny = CGRect(x: 0, y: 0, width: 100, height: 80)
        let cap = WindowArranger.capacity(area: tiny)
        XCTAssertEqual(cap.cols, 1)
        XCTAssertEqual(cap.rows, 1)
        XCTAssertEqual(cap.perPage, 1)
    }

    // MARK: grid

    func testFourWindowsInAGridTileTheScreenExactly() {
        let plan = WindowArranger.plan(count: 4, area: area, mode: .grid)
        XCTAssertEqual(plan.frames.count, 4)
        XCTAssertEqual(plan.columns, 2)
        XCTAssertEqual(plan.rows, 2)
        assertInside(plan.frames, area)
        XCTAssertEqual(plan.frames[0].width, area.width / 2, accuracy: 0.01)
        XCTAssertEqual(plan.frames[0].height, area.height / 2, accuracy: 0.01)
        // Row 2 starts exactly where row 1 ends — no gap, no overlap.
        XCTAssertEqual(plan.frames[2].minY, plan.frames[0].maxY, accuracy: 0.01)
    }

    /// The regression the Windows build shipped: a row escaping the work area
    /// because the tile size was fixed before the columns were counted.
    func testNoRowEverEscapesTheWorkArea() {
        for count in 1...9 {
            for mode in ArrangeMode.allCases {
                let plan = WindowArranger.plan(count: count, area: area, mode: mode, overlap: 0.4)
                assertInside(plan.frames, area)
            }
        }
    }

    func testGridTilesDoNotOverlap() {
        let plan = WindowArranger.plan(count: 6, area: area, mode: .grid)
        for i in plan.frames.indices {
            for j in plan.frames.indices where j > i {
                let a = plan.frames[i].insetBy(dx: 1, dy: 1)
                XCTAssertFalse(a.intersects(plan.frames[j].insetBy(dx: 1, dy: 1)),
                               "grid tiles \(i) and \(j) overlap")
            }
        }
    }

    func testSingleWindowFillsTheWholeArea() {
        let plan = WindowArranger.plan(count: 1, area: area, mode: .grid)
        XCTAssertEqual(plan.frames.count, 1)
        XCTAssertEqual(plan.frames[0], area)
    }

    func testZeroWindowsGivesAnEmptyPlan() {
        XCTAssertEqual(WindowArranger.plan(count: 0, area: area, mode: .grid), ArrangePlan())
    }

    // MARK: overlap

    /// More overlap must mean BIGGER windows — the whole point of the mode.
    func testMoreOverlapMakesWindowsWider() {
        let none = WindowArranger.plan(count: 3, area: area, mode: .lr, overlap: 0)
        let half = WindowArranger.plan(count: 3, area: area, mode: .lr, overlap: 0.5)
        XCTAssertGreaterThan(half.frames[0].width, none.frames[0].width)
        assertInside(half.frames, area)
    }

    func testZeroOverlapMatchesTheGrid() {
        let grid = WindowArranger.plan(count: 6, area: area, mode: .grid)
        let lr = WindowArranger.plan(count: 6, area: area, mode: .lr, overlap: 0)
        XCTAssertEqual(grid.frames, lr.frames)
    }

    func testOverlapIsClampedSoWindowsNeverCollapse() {
        let plan = WindowArranger.plan(count: 4, area: area, mode: .both, overlap: 5.0)
        assertInside(plan.frames, area)
        for f in plan.frames { XCTAssertGreaterThan(f.width, 0); XCTAssertGreaterThan(f.height, 0) }
    }

    func testTopToBottomOverlapsVerticallyOnly() {
        let plan = WindowArranger.plan(count: 4, area: area, mode: .tb, overlap: 0.5)
        // Columns keep their grid width...
        XCTAssertEqual(plan.frames[0].width, area.width / CGFloat(plan.columns), accuracy: 0.01)
        // ...while the rows are taller than an even split.
        XCTAssertGreaterThan(plan.frames[0].height, area.height / CGFloat(plan.rows))
    }

    // MARK: R→L

    func testRightToLeftPutsTheFirstWindowAgainstTheRightEdge() {
        let plan = WindowArranger.plan(count: 3, area: area, mode: .rl, overlap: 0.4)
        XCTAssertEqual(plan.frames[0].maxX, area.maxX, accuracy: 0.5)
        XCTAssertLessThan(plan.frames[1].minX, plan.frames[0].minX,
                          "the second window must sit to the LEFT of the first")
        assertInside(plan.frames, area)
    }

    func testLeftToRightPutsTheFirstWindowAgainstTheLeftEdge() {
        let plan = WindowArranger.plan(count: 3, area: area, mode: .lr, overlap: 0.4)
        XCTAssertEqual(plan.frames[0].minX, area.minX, accuracy: 0.5)
        XCTAssertGreaterThan(plan.frames[1].minX, plan.frames[0].minX)
    }

    // MARK: paging

    func testTwelveWindowsSplitIntoTwoPages() {
        let first = WindowArranger.plan(count: 12, area: area, mode: .grid, page: 0)
        XCTAssertEqual(first.perPage, 9)
        XCTAssertEqual(first.pageCount, 2)
        XCTAssertEqual(first.frames.count, 9)

        let second = WindowArranger.plan(count: 12, area: area, mode: .grid, page: 1)
        XCTAssertEqual(second.frames.count, 3, "the last page holds the remainder")
        XCTAssertEqual(second.page, 1)
        assertInside(second.frames, area)
    }

    func testAPageBeyondTheEndIsClampedNotCrashed() {
        let plan = WindowArranger.plan(count: 4, area: area, mode: .grid, page: 99)
        XCTAssertEqual(plan.page, 0, "4 windows is one page; page 99 clamps back to it")
        XCTAssertEqual(plan.frames.count, 4)
    }

    func testANegativePageIsClampedToZero() {
        let plan = WindowArranger.plan(count: 12, area: area, mode: .grid, page: -3)
        XCTAssertEqual(plan.page, 0)
    }

    // MARK: shape

    func testShapeNeverExceedsCapacity() {
        for count in 1...40 {
            let plan = WindowArranger.plan(count: count, area: area, mode: .grid)
            XCTAssertLessThanOrEqual(plan.columns, 3)
            XCTAssertLessThanOrEqual(plan.rows, 3)
            XCTAssertLessThanOrEqual(plan.frames.count, 9)
        }
    }

    func testEveryWindowOnThePageGetsAFrame() {
        for count in 1...9 {
            let plan = WindowArranger.plan(count: count, area: area, mode: .grid)
            XCTAssertEqual(plan.frames.count, count)
        }
    }
}
