import CoreGraphics
import Foundation

/// What a cat does in the menu bar: one short motion, then a long rest. The motion starts and
/// ends in the resting pose, and every cat shares this timing.
enum TriggerIconMotion {
    static let frameInterval: TimeInterval = 0.05
    /// Twelve moving poses (0.6s), then the tick that returns to rest.
    static let frameCount = 13
    /// Long enough that the status item image changes fewer than 47 times a minute.
    static let restRange: ClosedRange<TimeInterval> = 15...19

    static var duration: TimeInterval {
        Double(frameCount) * frameInterval
    }

    /// The last frame parks at phase 0, the pose the icon rests in.
    static func phase(frame: Int) -> CGFloat {
        guard frame > 0, frame < frameCount else { return 0 }
        return CGFloat(frame) / CGFloat(frameCount)
    }
}
