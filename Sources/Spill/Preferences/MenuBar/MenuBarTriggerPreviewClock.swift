import CoreGraphics
import Foundation

/// Computes preview animation phase using the same speeds and rest gaps as `TriggerIconAnimator`,
/// so Preferences previews match the live menu bar instead of looping faster than reality.
@MainActor
enum MenuBarTriggerPreviewClock {
    static let frameInterval: TimeInterval = TriggerIconAnimator.frameInterval

    static func cycleDuration(for style: MenuBarTriggerIconStyle) -> TimeInterval {
        if style.isColorKitten {
            return Double(MenuBarTriggerIconKittenRenderer.frameCount) * frameInterval
        }
        if style.loopsContinuously {
            return 1.0 / (Double(TriggerIconAnimator.loopStepPerFrame) / frameInterval)
        }
        let burstDuration = 1.0 / (Double(TriggerIconAnimator.baseStepPerFrame) / frameInterval)
        return burstDuration + TriggerIconAnimator.idleDelayRange.lowerBound
    }

    static func phase(
        for style: MenuBarTriggerIconStyle,
        elapsed: TimeInterval,
        isAnimated: Bool
    ) -> CGFloat {
        guard isAnimated, style.animates, elapsed.isFinite else {
            return 0
        }

        let clampedElapsed = max(elapsed, 0)
        if style.isColorKitten {
            let duration = cycleDuration(for: style)
            let local = clampedElapsed.truncatingRemainder(dividingBy: duration)
            return CGFloat(local / duration)
        }

        if style.loopsContinuously {
            let duration = cycleDuration(for: style)
            let local = clampedElapsed.truncatingRemainder(dividingBy: duration)
            return CGFloat(local / duration)
        }

        let burstDuration = 1.0 / (Double(TriggerIconAnimator.baseStepPerFrame) / frameInterval)
        let cycle = burstDuration + TriggerIconAnimator.idleDelayRange.lowerBound
        let local = clampedElapsed.truncatingRemainder(dividingBy: cycle)
        guard local < burstDuration else {
            return 0
        }
        return CGFloat(local / burstDuration)
    }
}
