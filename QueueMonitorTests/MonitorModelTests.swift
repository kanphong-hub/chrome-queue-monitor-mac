import XCTest
import CoreGraphics
@testable import QueueMonitor

/// Tests for the state machine itself. Everything here runs without a Mac
/// permission, without Chrome, and without touching a window — which is exactly
/// why the absence of these tests was the biggest gap in the first draft: every
/// serious bug found in review lived in this file and none of it was covered.
@MainActor
final class MonitorModelTests: XCTestCase {

    private let queue = "กำลังรอคิว | ThaiTicketMajor"
    private let seat  = "เลือกที่นั่ง | ThaiTicketMajor"

    private func window(_ id: CGWindowID, _ title: String, pid: pid_t = 501) -> ChromeWindow {
        ChromeWindow(id: id, title: title, pid: pid,
                     bounds: CGRect(x: 0, y: 0, width: 800, height: 600))
    }

    private func makeModel() -> MonitorModel {
        var settings = AppSettings()
        settings.profileNames = ["Profile 1", "Profile 2", "Profile 3"]
        let model = MonitorModel(settings: settings)
        model._testSetProfiles([
            ChromeProfile(directory: "Profile 1", name: "One"),
            ChromeProfile(directory: "Profile 2", name: "Two"),
            ChromeProfile(directory: "Profile 3", name: "")
        ])
        model.phase = .dashboard
        return model
    }

    private func poll(_ model: MonitorModel, _ windows: [ChromeWindow]) {
        model._testIngest(ScanResult(windows: windows, error: nil))
    }

    // MARK: enterDashboard's contract

    func testEnterDashboardClearsRunStateButKeepsTheWindowLabels() {
        let model = makeModel()
        model._testAssignLabel("Profile 1", to: 10, pid: 501)
        poll(model, [window(10, queue), window(11, queue), window(12, queue)])
        poll(model, [window(10, seat), window(11, queue), window(12, queue)])
        XCTAssertEqual(model.breakthroughs, [10])
        XCTAssertNotNil(model.queueTitle)

        model.page = 3
        model.enterDashboard()

        XCTAssertTrue(model.breakthroughs.isEmpty)
        XCTAssertNil(model.queueTitle, "the queue title is relearned for a new run")
        XCTAssertEqual(model.page, 0)
        XCTAssertEqual(model.profileForWindow[10], "Profile 1",
                       "the window→profile map is what the dashboard is FOR — it must survive")
    }

    // MARK: breakthrough behaviour through the model

    func testAWindowMustBeSeenInTheQueueBeforeItCanBreakThrough() {
        let model = makeModel()
        // Window 13 is still loading and never shows the queue title.
        poll(model, [window(10, queue), window(11, queue), window(12, queue), window(13, "New Tab")])
        XCTAssertEqual(model.queueTitle, queue)
        XCTAssertTrue(model.breakthroughs.isEmpty,
                      "a still-loading window is not a breakthrough")
        XCTAssertFalse(model._testSeenInQueue.contains(13))
    }

    func testABreakthroughIsReportedOnceTheWindowLeavesTheQueue() {
        let model = makeModel()
        poll(model, [window(10, queue), window(11, queue), window(12, queue)])
        XCTAssertTrue(model.breakthroughs.isEmpty)

        poll(model, [window(10, seat), window(11, queue), window(12, queue)])
        XCTAssertEqual(model.breakthroughs, [10])
        XCTAssertTrue(model.isFlashing(10))
    }

    func testTheQueueTitleIsLearnedOnceAndNotRecomputed() {
        let model = makeModel()
        poll(model, [window(10, queue), window(11, queue), window(12, queue)])
        XCTAssertEqual(model.queueTitle, queue)

        // Everyone gets through: the seat page is now the majority. A recomputed
        // crowd would flip and call the queue title the breakthrough.
        poll(model, [window(10, seat), window(11, seat), window(12, seat)])
        XCTAssertEqual(model.queueTitle, queue, "the latched title must not move")
        XCTAssertEqual(model.breakthroughs, [10, 11, 12])
    }

    func testRelearnClearsTheTitleAndTheHistory() {
        let model = makeModel()
        poll(model, [window(10, queue), window(11, queue), window(12, queue)])
        XCTAssertNotNil(model.queueTitle)

        model.relearnQueueTitle()
        XCTAssertNil(model.queueTitle)
        XCTAssertTrue(model._testSeenInQueue.isEmpty)
        XCTAssertTrue(model.breakthroughs.isEmpty)
    }

    // MARK: labels

    func testALabelSurvivesAWindowBeingMinimised() {
        let model = makeModel()
        model._testAssignLabel("Profile 1", to: 10, pid: 501)
        poll(model, [window(10, queue), window(11, queue), window(12, queue)])

        // Minimised windows drop off the on-screen list entirely.
        poll(model, [window(11, queue), window(12, queue)])
        poll(model, [window(10, queue), window(11, queue), window(12, queue)])

        XCTAssertEqual(model.profileForWindow[10], "Profile 1",
                       "a minimise must not turn Profile 1 into an anonymous #10")
    }

    /// macOS recycles window ids. A returning id under a different process is a
    /// DIFFERENT window, and inheriting the old label would point the user at
    /// the wrong account.
    func testARecycledWindowIDLosesItsLabel() {
        let model = makeModel()
        model._testAssignLabel("Profile 1", to: 10, pid: 501)
        poll(model, [window(10, queue), window(11, queue), window(12, queue)])
        XCTAssertEqual(model.profileForWindow[10], "Profile 1")

        poll(model, [window(10, queue, pid: 999), window(11, queue), window(12, queue)])
        XCTAssertNil(model.profileForWindow[10])
    }

    func testAnUnlabelledWindowShowsItsIDNotAnEmptyName() {
        let model = makeModel()
        XCTAssertEqual(model.label(for: window(77, queue)), "#77")
    }

    func testALabelledWindowPrefersTheProfileDisplayName() {
        let model = makeModel()
        model._testAssignLabel("Profile 1", to: 10, pid: 501)
        XCTAssertEqual(model.label(for: window(10, queue)), "One")
    }

    func testAProfileWithNoDisplayNameFallsBackToItsFolder() {
        let model = makeModel()
        model._testAssignLabel("Profile 3", to: 10, pid: 501)
        XCTAssertEqual(model.label(for: window(10, queue)), "Profile 3")
    }

    // MARK: ordering

    func testLabelledWindowsSortInTheOrderTheProfilesWereChosen() {
        let model = makeModel()
        model._testAssignLabel("Profile 3", to: 10, pid: 501)
        model._testAssignLabel("Profile 1", to: 20, pid: 501)
        model._testAssignLabel("Profile 2", to: 30, pid: 501)
        poll(model, [window(10, queue), window(20, queue), window(30, queue)])

        XCTAssertEqual(model.orderedWindows.map(\.id), [20, 30, 10])
    }

    func testHandOpenedWindowsSortAfterLabelledOnes() {
        let model = makeModel()
        model._testAssignLabel("Profile 1", to: 20, pid: 501)
        poll(model, [window(5, queue), window(20, queue), window(9, queue)])

        XCTAssertEqual(model.orderedWindows.map(\.id), [20, 5, 9],
                       "labelled first, then strays by id")
    }

    // MARK: paging

    func testPageNeverExceedsThePageCount() {
        let model = makeModel()
        model.page = 99
        poll(model, [window(10, queue), window(11, queue), window(12, queue)])
        XCTAssertLessThan(model.page, model.pageCount)
        XCTAssertGreaterThanOrEqual(model.page, 0)
    }

    func testPageCountIsAtLeastOneEvenWithNoWindows() {
        let model = makeModel()
        poll(model, [])
        XCTAssertGreaterThanOrEqual(model.pageCount, 1)
    }

    // MARK: refusals are visible

    /// Every action that cannot run without Accessibility must SAY so. CI has
    /// no Accessibility grant, which makes this the one place the refusal path
    /// can actually be exercised.
    func testActionsRefuseOutLoudWithoutAccessibility() {
        let model = makeModel()
        XCTAssertFalse(model.hasAccessibility, "CI never has the grant")

        model.raise(window(10, queue))
        XCTAssertTrue(model.statusMessage.contains("Accessibility"), model.statusMessage)

        model.statusMessage = ""
        model.close(window(10, queue))
        XCTAssertTrue(model.statusMessage.contains("Accessibility"), model.statusMessage)

        model.statusMessage = ""
        poll(model, [window(10, queue), window(11, queue), window(12, queue)])
        model.arrange()
        XCTAssertTrue(model.statusMessage.contains("Accessibility"), model.statusMessage)
    }

    func testScanErrorsReachTheModel() {
        let model = makeModel()
        model._testIngest(ScanResult(windows: [], error: "Screen Recording is off"))
        XCTAssertEqual(model.scanError, "Screen Recording is off")
    }
}
