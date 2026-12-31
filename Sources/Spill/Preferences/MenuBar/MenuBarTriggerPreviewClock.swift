import CoreGraphics
import Foundation

/// Preview animation for Preferences, playing the same motion at the same pace as
/// `TriggerIconAnimator`. A preview starts moving so hovering or selecting a card shows
/// motion at once, then rests for the shortest rest the menu bar would take.
enum MenuBarTriggerPreviewClock {
    static var cycleDuration: TimeInterval {
        TriggerIconMotion.duration + TriggerIconMotion.restRange.lowerBound
    }

    /// Times within one cycle at which the preview's pose changes.
    static var frameOffsets: [TimeInterval] {
        (0...TriggerIconMotion.frameCount).map { Double($0) * TriggerIconMotion.frameInterval }
    }

    static func phase(elapsed: TimeInterval, isAnimated: Bool) -> CGFloat {
        guard isAnimated, elapsed.isFinite else {
            return 0
        }

        let local = max(elapsed, 0).truncatingRemainder(dividingBy: cycleDuration)
        // The nudge keeps a tick that lands exactly on a frame boundary on that frame.
        let frame = Int((local / TriggerIconMotion.frameInterval + 0.001).rounded(.down))
        return TriggerIconMotion.phase(frame: frame)
    }
}
