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

        animator.start(for: .catLine)
        animator.start(for: .catLine)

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

    func testEveryClipEndsInRestWithNoFrameTimerAndNoFurtherRedraws() {
        for style in MenuBarTriggerIconStyle.allCases {
            let motion = TriggerIconMotion.forStyle(style)
            let animator = TriggerIconAnimator.makeForTesting()
            var redraws = 0
            animator.onFrame = { redraws += 1 }
            defer { animator.stop() }
            animator.start(for: style)

            for clip in motion.clips.indices {
                XCTAssertEqual(animator.clipIndexForTesting, clip)
                redraws = 0
                animator.startClipForTesting()
                XCTAssertTrue(animator.hasFrameTimerForTesting, "\(style)")
                XCTAssertFalse(animator.hasRestTimerForTesting, "\(style)")

                for _ in 0..<motion.frameCount(clip: clip) {
                    animator.advanceFrameForTesting()
                }

                XCTAssertFalse(animator.hasFrameTimerForTesting, "\(style) must stop its frame timer")
                XCTAssertTrue(animator.hasRestTimerForTesting, "\(style)")
                XCTAssertEqual(animator.phase, 0, "\(style)")
                XCTAssertEqual(redraws, motion.frameCount(clip: clip), "\(style)")

                // A tick queued before the timer stopped must change nothing.
                animator.advanceFrameForTesting()
                XCTAssertEqual(redraws, motion.frameCount(clip: clip), "\(style)")
                XCTAssertEqual(animator.phase, 0, "\(style)")
            }
            XCTAssertEqual(animator.clipIndexForTesting, 0, "\(style) starts its clips over")
        }
    }

    /// The real run loop timer, not the test hook: the shortest clip plays and then stops.
    func testRealFrameTimerPlaysAClipAndStops() {
        let animator = TriggerIconAnimator.makeForTesting()
        defer { animator.stop() }
        let motion = TriggerIconMotion.forStyle(.catLine)
        var redraws = 0
        animator.onFrame = { redraws += 1 }
        animator.start(for: .catLine)
        animator.startClipForTesting()

        let finished = expectation(description: "clip finished")
        finished.assertForOverFulfill = false
        let poll = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
            MainActor.assumeIsolated {
                if animator.hasRestTimerForTesting { finished.fulfill() }
            }
        }
        wait(for: [finished], timeout: 10)
        poll.invalidate()

        let played = redraws
        XCTAssertEqual(played, motion.frameCount(clip: 0))
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        XCTAssertEqual(redraws, played, "nothing redraws while resting")
        XCTAssertFalse(animator.hasFrameTimerForTesting)
    }

    func testStopMidClipRedrawsTheRestingPose() {
        let animator = TriggerIconAnimator.makeForTesting()
        var redraws = 0
        animator.onFrame = { redraws += 1 }
        animator.start(for: .catWalking)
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

        animator.start(for: .catLine)
        animator.startClipForTesting()
        animator.advanceFrameForTesting()
        animator.start(for: .catSleeping)

        XCTAssertEqual(animator.phase, 0)
        XCTAssertEqual(animator.clipIndexForTesting, 0)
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
            animator.start(for: .catPeeking)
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

    func testEveryCatMovesUnderFifteenPercentOfTheTimeAndFarBelowTheRetiredLoop() throws {
        for style in MenuBarTriggerIconStyle.allCases {
            let motion = TriggerIconMotion.forStyle(style)
            var changes = 0
            var previous = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: style, size: 18))
            for clip in motion.clips.indices {
                for frame in 1...motion.frameCount(clip: clip) {
                    let next = try XCTUnwrap(MenuBarTriggerIconRenderer.image(
                        style: style, phase: motion.phase(clip: clip, frame: frame), size: 18
                    ))
                    if next !== previous { changes += 1 }
                    previous = next
                }
            }

            let moving = motion.clips.indices.reduce(0) { $0 + motion.duration(clip: $1) }
            let meanRest = (motion.restRange.lowerBound + motion.restRange.upperBound) / 2
            let total = moving + meanRest * Double(motion.clips.count)
            let perMinute = Double(changes) / total * 60
            print(String(
                format: "trigger-cpu %@ moving=%.1f%% imageChangesPerMinute=%.0f (retired loop %.0f)",
                style.rawValue, moving / total * 100, perMinute, retiredLoopImageChangesPerMinute
            ))

            XCTAssertLessThanOrEqual(moving / total, 0.15, "\(style)")
            XCTAssertLessThan(perMinute, retiredLoopImageChangesPerMinute / 8, "\(style)")
        }
    }

    func testPreviewPlaysTheSameClipsAndStaysStillWhileResting() {
        for style in MenuBarTriggerIconStyle.allCases {
            let motion = TriggerIconMotion.forStyle(style)
            let firstClip = motion.duration(clip: 0)

            XCTAssertEqual(MenuBarTriggerPreviewClock.phase(for: style, elapsed: 0.5, isAnimated: false), 0)
            XCTAssertGreaterThan(MenuBarTriggerPreviewClock.phase(for: style, elapsed: 0.5, isAnimated: true), 0)
            XCTAssertEqual(
                MenuBarTriggerPreviewClock.phase(for: style, elapsed: firstClip + 1, isAnimated: true), 0
            )

            let start = Date(timeIntervalSince1970: 1_000)
            let entries = MenuBarTriggerPreviewSchedule(style: style, start: start)
                .entries(from: start, mode: .normal)
            var iterator = entries.makeIterator()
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
            XCTAssertGreaterThanOrEqual(longestGap, motion.restRange.lowerBound - 0.001, "\(style)")
        }
    }
}
#endif
