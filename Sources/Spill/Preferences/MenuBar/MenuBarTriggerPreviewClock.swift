import CoreGraphics
import Foundation

/// Preview animation for Preferences, playing the same clips at the same pace as
/// `TriggerIconAnimator`. A preview starts with a clip so hovering or selecting a card shows
/// motion at once, then rests for the shortest rest the menu bar would take.
enum MenuBarTriggerPreviewClock {
    static func cycleDuration(for style: MenuBarTriggerIconStyle) -> TimeInterval {
        let motion = TriggerIconMotion.forStyle(style)
        return motion.clips.indices.reduce(0) {
            $0 + motion.duration(clip: $1) + motion.restRange.lowerBound
        }
    }

    /// Times within one cycle at which the preview's pose changes.
    static func frameOffsets(for style: MenuBarTriggerIconStyle) -> [TimeInterval] {
        let motion = TriggerIconMotion.forStyle(style)
        var offsets: [TimeInterval] = []
        var clipStart: TimeInterval = 0
        for clip in motion.clips.indices {
            offsets += (0...motion.frameCount(clip: clip)).map {
                clipStart + Double($0) * motion.frameInterval
            }
            clipStart += motion.duration(clip: clip) + motion.restRange.lowerBound
        }
        return offsets
    }

    static func phase(
        for style: MenuBarTriggerIconStyle,
        elapsed: TimeInterval,
        isAnimated: Bool
    ) -> CGFloat {
        guard isAnimated, elapsed.isFinite else {
            return 0
        }

        let motion = TriggerIconMotion.forStyle(style)
        var local = max(elapsed, 0).truncatingRemainder(dividingBy: cycleDuration(for: style))
        for clip in motion.clips.indices {
            let span = motion.duration(clip: clip) + motion.restRange.lowerBound
            if local < span {
                // The nudge keeps a tick that lands exactly on a frame boundary on that frame.
                let frame = Int((local / motion.frameInterval + 0.001).rounded(.down))
                return motion.phase(clip: clip, frame: frame)
            }
            local -= span
        }
        return 0
    }
}
