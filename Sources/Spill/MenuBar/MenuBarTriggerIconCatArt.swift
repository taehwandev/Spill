import AppKit

/// The four cats for the menu bar trigger, drawn as monochrome template glyphs so AppKit tints
/// them like the SF Symbols beside them.
///
/// `phase` is the progress through one short motion, from 0 to 1. Both ends are the resting
/// pose; `TriggerIconMotion` plays the frames in between.
@MainActor
enum MenuBarTriggerIconCatArt {
    static func draw(_ style: MenuBarTriggerIconStyle, on canvas: CatCanvas, phase: CGFloat) {
        let motion = Motion(phase: phase)
        switch style {
        case .catLoaf:
            drawLoaf(on: canvas, motion: motion)
        case .catBackview:
            drawBackview(on: canvas, motion: motion)
        case .catStretch:
            drawStretch(on: canvas, motion: motion)
        case .catPawWash:
            drawPawWash(on: canvas, motion: motion)
        }
    }

    /// The curves every cat moves along.
    struct Motion {
        /// Rises from 0 to 1 and back.
        let envelope: CGFloat
        /// One full swing to each side.
        let swing: CGFloat
        /// Two swings to each side.
        let doubleSwing: CGFloat

        init(phase: CGFloat) {
            guard phase > 0, phase < 1 else {
                (envelope, swing, doubleSwing) = (0, 0, 0)
                return
            }
            let rise = sin(.pi * phase)
            envelope = rise * rise
            swing = sin(2 * .pi * phase) * envelope
            doubleSwing = sin(4 * .pi * phase) * envelope
        }
    }

    static func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: x, y: y)
    }
}
