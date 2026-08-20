import XCTest
import CoreGraphics
@testable import QueueMonitor

final class BreakthroughDetectorTests: XCTestCase {

    private func window(_ id: CGWindowID, _ title: String) -> ChromeWindow {
        ChromeWindow(id: id, title: title, pid: 501,
                     bounds: CGRect(x: 0, y: 0, width: 800, height: 600))
    }

    private let queue = "กำลังรอคิว | ThaiTicketMajor"
    private let seat  = "เลือกที่นั่ง | ThaiTicketMajor"

    private func ids(_ windows: [ChromeWindow], queueTitle: String?, seen: Set<CGWindowID>) -> Set<CGWindowID> {
        BreakthroughDetector.breakthroughIDs(from: windows, queueTitle: queueTitle, seenInQueue: seen)
    }

    // MARK: learning the queue title

    func testTheCrowdTitleIsTheMajority() {
        XCTAssertEqual(BreakthroughDetector.crowdTitle([queue, queue, queue, seat]), queue)
    }

    func testNoMajorityMeansNothingIsLearned() {
        XCTAssertNil(BreakthroughDetector.crowdTitle(["A", "B", "C", "D"]))
    }

    func testTooFewWindowsMeansNothingIsLearned() {
        XCTAssertNil(BreakthroughDetector.crowdTitle([queue, seat]))
    }

    func testBlankTitlesAreIgnoredWhenLearning() {
        XCTAssertEqual(BreakthroughDetector.crowdTitle(["", queue, queue, queue, ""]), queue)
    }

    func testATieResolvesTheSameWayEveryTime() {
        let titles = ["A", "A", "B", "B", "C"]
        let first = BreakthroughDetector.crowdTitle(titles)
        for _ in 0..<20 {
            XCTAssertEqual(BreakthroughDetector.crowdTitle(titles.shuffled()), first)
        }
    }

    // MARK: detecting a breakthrough

    func testTheOddOneOutIsTheBreakthrough() {
        let windows = [window(1, queue), window(2, queue), window(3, queue),
                       window(4, seat),  window(5, queue)]
        XCTAssertEqual(ids(windows, queueTitle: queue, seen: [1, 2, 3, 4, 5]), [4])
    }

    func testEveryoneStillQueueingMeansNoBreakthrough() {
        let windows = (1...6).map { window(CGWindowID($0), queue) }
        XCTAssertTrue(ids(windows, queueTitle: queue, seen: Set(1...6)).isEmpty)
    }

    /// THE bug this rewrite exists for. Once more than half the fleet is
    /// through, a recomputed majority makes the SEAT page the crowd, and the
    /// windows still waiting get announced as breakthroughs while the real ones
    /// go quiet — with the whole set inverting on alternate polls at the
    /// crossing. A latched title cannot do that.
    func testAMajorityGettingThroughDoesNotInvertTheAnswer() {
        var windows = (1...7).map { window(CGWindowID($0), seat) }
        windows += (8...12).map { window(CGWindowID($0), queue) }

        let result = ids(windows, queueTitle: queue, seen: Set(1...12))
        XCTAssertEqual(result, Set(1...7), "only the seven that changed page are through")
        for id in 8...12 {
            XCTAssertFalse(result.contains(CGWindowID(id)),
                           "window \(id) is still queueing and must not be flagged")
        }
    }

    func testTheAnswerIsStableAcrossTheHalfwayCrossing() {
        for through in 1...11 {
            var windows = (1...through).map { window(CGWindowID($0), seat) }
            windows += ((through + 1)...12).map { window(CGWindowID($0), queue) }
            XCTAssertEqual(ids(windows, queueTitle: queue, seen: Set(1...12)),
                           Set((1...through).map(CGWindowID.init)),
                           "at \(through) through, the answer must not flip")
        }
    }

    /// A window still LOADING shows "New Tab" or the bare site name while the
    /// others already show the queue. Without the seen-in-queue rule it is
    /// announced as a breakthrough on the very first poll and the screen is
    /// yanked to a blank page at the start of every run.
    func testAWindowNeverSeenInTheQueueIsNotABreakthrough() {
        let windows = [window(1, queue), window(2, queue), window(3, queue),
                       window(4, "New Tab")]
        XCTAssertTrue(ids(windows, queueTitle: queue, seen: [1, 2, 3]).isEmpty)
    }

    func testNothingIsReportedBeforeTheTitleIsLearned() {
        let windows = [window(1, queue), window(2, seat), window(3, queue)]
        XCTAssertTrue(ids(windows, queueTitle: nil, seen: [1, 2, 3]).isEmpty)
        XCTAssertTrue(ids(windows, queueTitle: "", seen: [1, 2, 3]).isEmpty)
    }

    /// A blank title means Screen Recording lapsed, not that a window got
    /// through. Treating it as a breakthrough would alarm on everything at once.
    func testBlankTitlesAreNeverBreakthroughs() {
        let windows = [window(1, queue), window(2, queue), window(3, ""), window(4, "")]
        XCTAssertTrue(ids(windows, queueTitle: queue, seen: [1, 2, 3, 4]).isEmpty)
    }

    func testIdsShowingTheQueueTitle() {
        let windows = [window(1, queue), window(2, seat), window(3, queue), window(4, "")]
        XCTAssertEqual(BreakthroughDetector.idsShowingQueueTitle(windows, queueTitle: queue), [1, 3])
        XCTAssertTrue(BreakthroughDetector.idsShowingQueueTitle(windows, queueTitle: nil).isEmpty)
    }

    func testEmptyInput() {
        XCTAssertTrue(ids([], queueTitle: queue, seen: []).isEmpty)
        XCTAssertNil(BreakthroughDetector.crowdTitle([]))
    }
}
