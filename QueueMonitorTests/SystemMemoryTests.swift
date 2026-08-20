import XCTest
@testable import QueueMonitor

final class SystemMemoryTests: XCTestCase {

    func testPhysicalMemoryIsPlausible() {
        XCTAssertGreaterThan(SystemMemory.physicalMegabytes(), 1000)
    }

    func testThePageCountsAreReadable() {
        guard let p = SystemMemory.pageCounts() else {
            return XCTFail("host_statistics64 failed — the whole RAM floor is dead")
        }
        XCTAssertGreaterThan(p.pageSize, 0)
        XCTAssertGreaterThan(p.wired, 0)
        XCTAssertGreaterThan(p.active, 0)
    }

    /// Available must be strictly LESS than physical. The formula this replaced
    /// (free + inactive + purgeable) double-counted and stayed multi-gigabyte on
    /// a machine that was already swapping, so the floor could never fire.
    func testAvailableIsLessThanPhysicalAndAboveZero() {
        let available = SystemMemory.availableMegabytes()
        let physical = SystemMemory.physicalMegabytes()
        XCTAssertGreaterThan(available, 0, "0 means unreadable and disables the floor")
        XCTAssertLessThan(available, physical,
                          "wired + active + compressed can never be zero on a running Mac")
    }

    func testHeadroomBlocksBelowTheFloor() {
        XCTAssertFalse(SystemMemory.hasHeadroom(floorMB: 1200, availableMB: 800))
        XCTAssertTrue(SystemMemory.hasHeadroom(floorMB: 1200, availableMB: 1200))
        XCTAssertTrue(SystemMemory.hasHeadroom(floorMB: 1200, availableMB: 4000))
    }

    func testAZeroFloorDisablesTheCheck() {
        XCTAssertTrue(SystemMemory.hasHeadroom(floorMB: 0, availableMB: 1))
        XCTAssertTrue(SystemMemory.hasHeadroom(floorMB: -5, availableMB: 1))
    }

    /// An unreadable measurement must never become a silent reason nothing
    /// launches — that failure mode is invisible and infuriating.
    func testAnUnreadableMeasurementNeverBlocks() {
        XCTAssertTrue(SystemMemory.hasHeadroom(floorMB: 4000, availableMB: 0))
    }

    func testRoomForMoreWindowsIsPessimisticAndNeverNegative() {
        XCTAssertEqual(SystemMemory.roomForMoreWindows(availableMB: 3000, floorMB: 1200), 7)
        XCTAssertEqual(SystemMemory.roomForMoreWindows(availableMB: 900, floorMB: 1200), 0)
        XCTAssertEqual(SystemMemory.roomForMoreWindows(availableMB: 0, floorMB: 1200), 0)
    }
}
