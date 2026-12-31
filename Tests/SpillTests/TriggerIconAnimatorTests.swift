import AppKit
import XCTest
@testable import Spill

// The animator's testing hooks are compiled only in DEBUG builds.
#if DEBUG
@MainActor
final class TriggerIconAnimatorTests: XCTestCase {
    /// Image changes per minute of the retired white cat: a 12fps loop that never paused.
    private let retiredLoopImageChangesPerMinute = 720.0

    func testStartIsIdempotentAndRestsBeforeMoving() {
        let animator = TriggerIconAnimator.makeForTesting()
        defer { animator.stop() }

        animator.start(for: .catLoaf)
        animator.start(for: .catLoaf)

        XCTAssertTrue(animator.isRunningForTesting)
        XCTAssertTrue(animator.hasRestTimerForTesting)
        XCTAssertFalse(animator.hasFrameTimerForTesting)

        animator.stop()
        animator.stop()

        XCTAssertFalse(animator.isRunningForTesting)
        XCTAssertFalse(animator.hasRestTimerForTesting)
        XCTAssertFalse(animator.hasFrameTimerForTesting)
        XCTAssertEqual(animator.phase, 0)
    }

    func testEveryMotionEndsInRestWithNoFrameTimerAndNoFurtherRedraws() {
        for style in MenuBarTriggerIconStyle.allCases {
            let animator = TriggerIconAnimator.makeForTesting()
            var redraws = 0
            animator.onFrame = { redraws += 1 }
            defer { animator.stop() }
            animator.start(for: style)

            for _ in 0..<2 {
                redraws = 0
                animator.startClipForTesting()
                XCTAssertTrue(animator.hasFrameTimerForTesting, "\(style)")
                XCTAssertFalse(animator.hasRestTimerForTesting, "\(style)")

                for _ in 0..<TriggerIconMotion.frameCount {
                    animator.advanceFrameForTesting()
                }

                XCTAssertFalse(animator.hasFrameTimerForTesting, "\(style) must stop its frame timer")
                XCTAssertTrue(animator.hasRestTimerForTesting, "\(style)")
                XCTAssertEqual(animator.phase, 0, "\(style)")
                XCTAssertEqual(redraws, TriggerIconMotion.frameCount, "\(style)")

                // A tick queued before the timer stopped must change nothing.
                animator.advanceFrameForTesting()
                XCTAssertEqual(redraws, TriggerIconMotion.frameCount, "\(style)")
                XCTAssertEqual(animator.phase, 0, "\(style)")
            }
        }
    }

    /// The real run loop timer, not the test hook: one motion plays and then stops.
    func testRealFrameTimerPlaysAMotionAndStops() {
        let animator = TriggerIconAnimator.makeForTesting()
        defer { animator.stop() }
        var redraws = 0
        animator.onFrame = { redraws += 1 }
        animator.start(for: .catLoaf)
        animator.startClipForTesting()

        let finished = expectation(description: "motion finished")
        finished.assertForOverFulfill = false
        let poll = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
            MainActor.assumeIsolated {
                if animator.hasRestTimerForTesting { finished.fulfill() }
            }
        }
        wait(for: [finished], timeout: 10)
        poll.invalidate()

        let played = redraws
        XCTAssertEqual(played, TriggerIconMotion.frameCount)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        XCTAssertEqual(redraws, played, "nothing redraws while resting")
        XCTAssertFalse(animator.hasFrameTimerForTesting)
    }

    func testStopMidMotionRedrawsTheRestingPose() {
        let animator = TriggerIconAnimator.makeForTesting()
        var redraws = 0
        animator.onFrame = { redraws += 1 }
        animator.start(for: .catStretch)
        animator.startClipForTesting()
        animator.advanceFrameForTesting()
        XCTAssertGreaterThan(animator.phase, 0)

        animator.stop()

        XCTAssertEqual(animator.phase, 0)
        XCTAssertEqual(redraws, 2)
        XCTAssertFalse(animator.hasFrameTimerForTesting)
        XCTAssertFalse(animator.hasRestTimerForTesting)
    }

    func testSwitchingStylesRestartsFromRest() {
        let animator = TriggerIconAnimator.makeForTesting()
        defer { animator.stop() }

        animator.start(for: .catLoaf)
        animator.startClipForTesting()
        animator.advanceFrameForTesting()
        animator.start(for: .catBackview)

        XCTAssertEqual(animator.phase, 0)
        XCTAssertTrue(animator.hasRestTimerForTesting)
        XCTAssertFalse(animator.hasFrameTimerForTesting)
    }

    func testDisplaySleepAndInactiveSessionStopEveryTimer() {
        let setters: [(TriggerIconAnimator, Bool) -> Void] = [
            { $0.setScreensAsleepForTesting($1) },
            { $0.setSessionInactiveForTesting($1) },
        ]
        for suspend in setters {
            let animator = TriggerIconAnimator.makeForTesting()
            defer { animator.stop() }
            animator.start(for: .catPawWash)
            animator.startClipForTesting()
            animator.advanceFrameForTesting()

            suspend(animator, true)

            XCTAssertFalse(animator.hasFrameTimerForTesting)
            XCTAssertFalse(animator.hasRestTimerForTesting)
            XCTAssertEqual(animator.phase, 0)
            animator.startClipForTesting()
            XCTAssertFalse(animator.hasFrameTimerForTesting, "a queued wake must not move a hidden icon")

            suspend(animator, false)

            XCTAssertTrue(animator.hasRestTimerForTesting)
            XCTAssertFalse(animator.hasFrameTimerForTesting)
        }
    }

    /// The busiest cat of the replaced set changed the image 47 to 65 times a minute.
    func testEveryCatChangesTheImageLessOftenThanTheReplacedCats() throws {
        XCTAssertEqual(Double(TriggerIconMotion.frameCount - 1) * TriggerIconMotion.frameInterval, 0.6, accuracy: 1e-9)
        for style in MenuBarTriggerIconStyle.allCases {
            var changes = 0
            var previous = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: style))
            for frame in 1...TriggerIconMotion.frameCount {
                let next = try XCTUnwrap(MenuBarTriggerIconRenderer.image(
                    style: style, phase: TriggerIconMotion.phase(frame: frame)
                ))
                if next !== previous { changes += 1 }
                previous = next
            }

            let meanRest = (TriggerIconMotion.restRange.lowerBound + TriggerIconMotion.restRange.upperBound) / 2
            let total = TriggerIconMotion.duration + meanRest
            let perMinute = Double(changes) / total * 60
            let worst = Double(changes) / (TriggerIconMotion.duration + TriggerIconMotion.restRange.lowerBound) * 60
            print(String(
                format: "trigger-cpu %@ moving=%.1f%% imageChangesPerMinute=%.0f worst=%.0f (retired loop %.0f)",
                style.rawValue, TriggerIconMotion.duration / total * 100, perMinute, worst,
                retiredLoopImageChangesPerMinute
            ))

            XCTAssertLessThan(TriggerIconMotion.duration / total, 0.05, "\(style)")
            XCTAssertLessThan(worst, 52, "\(style)")
            XCTAssertLessThan(perMinute, 47, "\(style)")
        }
    }

    func testPreviewPlaysTheSameMotionAndStaysStillWhileResting() {
        XCTAssertEqual(MenuBarTriggerPreviewClock.phase(elapsed: 0.3, isAnimated: false), 0)
        XCTAssertGreaterThan(MenuBarTriggerPreviewClock.phase(elapsed: 0.3, isAnimated: true), 0)
        XCTAssertEqual(
            MenuBarTriggerPreviewClock.phase(elapsed: TriggerIconMotion.duration + 1, isAnimated: true), 0
        )

        let start = Date(timeIntervalSince1970: 1_000)
        var iterator = MenuBarTriggerPreviewSchedule(start: start)
            .entries(from: start, mode: .normal)
            .makeIterator()
        var previous = start
        var longestGap: TimeInterval = 0
        for index in 0..<200 {
            guard let next = iterator.next() else { return XCTFail("the schedule never ends") }
            if index > 0 {
                XCTAssertGreaterThan(next, previous)
                longestGap = max(longestGap, next.timeIntervalSince(previous))
            }
            previous = next
        }
        XCTAssertGreaterThanOrEqual(longestGap, TriggerIconMotion.restRange.lowerBound - 0.001)
    }
}
#endif
