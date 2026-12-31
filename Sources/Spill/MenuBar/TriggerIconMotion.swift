import CoreGraphics
import Foundation

/// What one cat does in the menu bar: short stretches of its motion loop, played one at a
/// time with long rests in between. Every stretch starts and ends in the resting pose.
struct TriggerIconMotion: Sendable {
    let clips: [ClosedRange<CGFloat>]
    /// Seconds one whole phase loop (0...1) takes at this cat's natural pace.
    let loopDuration: TimeInterval
    let frameInterval: TimeInterval
    let restRange: ClosedRange<TimeInterval>

    func frameCount(clip index: Int) -> Int {
        let length = Double(clips[index].upperBound - clips[index].lowerBound)
        return max(1, Int((length * loopDuration / frameInterval).rounded()))
    }

    func duration(clip index: Int) -> TimeInterval {
        Double(frameCount(clip: index)) * frameInterval
    }

    /// The last frame parks at phase 0, the pose the icon rests in.
    func phase(clip index: Int, frame: Int) -> CGFloat {
        let count = frameCount(clip: index)
        guard frame < count else { return 0 }
        let clip = clips[index]
        return clip.lowerBound + (clip.upperBound - clip.lowerBound) * CGFloat(max(frame, 0)) / CGFloat(count)
    }

    static func forStyle(_ style: MenuBarTriggerIconStyle) -> TriggerIconMotion {
        let twelfth = 1.0 / 12.0
        // The line and sleeping cats were designed around a 6.4s loop, the other two around 6s.
        let slowLoop = twelfth / 0.013

        switch style {
        case .catLine:
            // A tail sway, a sway with a blink, a sway with an ear twitch.
            return TriggerIconMotion(
                clips: [0...(1.0 / 3), (1.0 / 3)...0.5, (2.0 / 3)...(5.0 / 6)],
                loopDuration: slowLoop, frameInterval: twelfth, restRange: 12...20
            )
        case .catSleeping:
            // One slow breath; every other one also flicks an ear and the tail tip.
            return TriggerIconMotion(
                clips: [0...0.5, 0.5...1],
                loopDuration: slowLoop, frameInterval: 1.0 / 8.0, restRange: 24...36
            )
        case .catPeeking:
            // Both paws knead once; then with an ear twitch; then with a happy-eyed smile.
            return TriggerIconMotion(
                clips: [0...0.25, 0.25...0.5, 0.625...0.875],
                loopDuration: 6, frameInterval: twelfth, restRange: 12...20
            )
        case .catWalking:
            // Two strides; then two more with a blink.
            return TriggerIconMotion(
                clips: [0...(1.0 / 3), 0.5...(5.0 / 6)],
                loopDuration: 6, frameInterval: twelfth, restRange: 16...24
            )
        }
    }
}
