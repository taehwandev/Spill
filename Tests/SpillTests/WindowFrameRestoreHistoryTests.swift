import ApplicationServices
import XCTest
@testable import Spill

/// Application elements stand in for windows: they compare with `CFEqual`
/// and creating them needs no Accessibility permission.
final class WindowFrameRestoreHistoryTests: XCTestCase {
    private let original = CGRect(x: 120, y: 160, width: 640, height: 480)
    private let leftHalf = CGRect(x: 0, y: 0, width: 720, height: 900)

    func testPopsFramesSequentially() {
        var history = WindowFrameRestoreHistory(maxDepth: 3)
        history.record(original, for: window(1))
        history.record(leftHalf, for: window(1))

        XCTAssertEqual(history.nextRestoreFrame(for: window(1)), leftHalf)
        history.confirmRestore(for: window(1))
        XCTAssertEqual(history.nextRestoreFrame(for: window(1)), original)
        history.confirmRestore(for: window(1))

        XCTAssertFalse(history.canRestore(window(1)))
        XCTAssertNil(history.nextRestoreFrame(for: window(1)))
    }

    func testCapsStoredFramesPerWindow() {
        var history = WindowFrameRestoreHistory(maxDepth: 2)
        history.record(original, for: window(1))
        history.record(leftHalf, for: window(1))
        history.record(original, for: window(1))

        XCTAssertEqual(history.frames(for: window(1)), [leftHalf, original])
    }

    func testRestoreUsesOnlyTheSameWindowsFrames() {
        var history = WindowFrameRestoreHistory()
        XCTAssertTrue(history.move(window(1), from: original, to: leftHalf, isRestore: false) { _ in true })

        XCTAssertNil(history.nextRestoreFrame(for: window(2)))
        XCTAssertFalse(history.canRestore(window(2)))
        XCTAssertEqual(history.nextRestoreFrame(for: window(1)), original)
    }

    func testEvictsTheLeastRecentlyMovedWindow() {
        var history = WindowFrameRestoreHistory(maxWindows: 2)
        history.record(original, for: window(1))
        history.record(original, for: window(2))
        history.record(leftHalf, for: window(1))
        history.record(original, for: window(3))

        XCTAssertTrue(history.canRestore(window(1)))
        XCTAssertFalse(history.canRestore(window(2)))
        XCTAssertTrue(history.canRestore(window(3)))
    }

    func testMoveToTheCurrentFrameRecordsNothing() {
        var history = WindowFrameRestoreHistory()
        let nearlyLeftHalf = CGRect(x: 2, y: -2, width: 720, height: 900)

        XCTAssertTrue(history.move(window(1), from: nearlyLeftHalf, to: leftHalf, isRestore: false) { _ in true })

        XCTAssertFalse(history.canRestore(window(1)))
    }

    func testFailedMoveLeavesEarlierRecordsIntact() {
        var history = WindowFrameRestoreHistory(maxDepth: 1)
        history.record(original, for: window(1))

        XCTAssertFalse(history.move(window(1), from: leftHalf, to: leftHalf, isRestore: false) { _ in false })
        XCTAssertEqual(history.frames(for: window(1)), [original])

        XCTAssertFalse(history.move(window(1), from: leftHalf, to: original, isRestore: false) { _ in false })
        XCTAssertEqual(history.frames(for: window(1)), [original])
    }

    private func window(_ pid: pid_t) -> AXUIElement {
        AXUIElementCreateApplication(pid)
    }
}
