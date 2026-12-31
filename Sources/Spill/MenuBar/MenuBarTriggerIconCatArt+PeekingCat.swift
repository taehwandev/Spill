import AppKit

// MARK: - Peeking kneading cat

extension MenuBarTriggerIconCatArt {
    /// Plump mochi-cheeked kitten peeking up from the bottom edge of the menu
    /// bar with two foreground paws gently kneading in turn, soft head tilt,
    /// playful ear twitch, and a happy curved eye smile.
    static func drawPeekingCat(on canvas: CharacterCanvas, phase: CGFloat) {
        let knead = sin(2 * .pi * 4 * phase)
        let bob = (1 - cos(2 * .pi * 8 * phase)) * 0.5 * -0.016
        let tilt = -knead * 0.075
        let pivot = CGPoint(x: 0.50, y: 0.58)
        let offset = CGPoint(x: 0, y: bob)
        let earTwitch = smoothPulse(phase, start: 0.26, end: 0.42)
        let smile = smoothPulse(phase, start: 0.64, end: 0.78)

        let head = mochiCatHeadContour(
            on: canvas,
            earTwitch: earTwitch,
            topY: 0.13,
            foreheadY: 0.295,
            templeY: 0.42,
            cheekY: 0.58,
            chinY: 0.79,
            cheekHalfWidth: 0.39,
            templeHalfWidth: 0.33,
            earTipX: 0.285,
            earInnerX: 0.135,
            pivot: pivot,
            angle: tilt,
            offset: offset
        )
        NSColor.black.setFill()
        head.fill()

        let leftEye = transform(CGPoint(x: 0.35, y: 0.53), pivot: pivot, angle: tilt, offset: offset)
        let rightEye = transform(CGPoint(x: 0.65, y: 0.53), pivot: pivot, angle: tilt, offset: offset)
        if smile > 0.35 {
            cutHappyEyeArc(on: canvas, center: leftEye, halfWidth: 0.066, arch: 0.044, angle: tilt, lineWidth: 0.050)
            cutHappyEyeArc(on: canvas, center: rightEye, halfWidth: 0.066, arch: 0.044, angle: tilt, lineWidth: 0.050)
        } else {
            cutRotatedOval(on: canvas, center: leftEye, rx: 0.054, ry: 0.064, angle: tilt)
            cutRotatedOval(on: canvas, center: rightEye, rx: 0.054, ry: 0.064, angle: tilt)
        }

        let leftLift = max(0, knead)
        let rightLift = max(0, -knead)
        drawPeekingPaw(
            on: canvas,
            center: CGPoint(x: 0.295 + leftLift * 0.015, y: 0.815 - leftLift * 0.095),
            angle: -0.14 + leftLift * 0.24
        )
        drawPeekingPaw(
            on: canvas,
            center: CGPoint(x: 0.705 - rightLift * 0.015, y: 0.815 - rightLift * 0.095),
            angle: 0.14 - rightLift * 0.24
        )
    }

    private static func drawPeekingPaw(on canvas: CharacterCanvas, center: CGPoint, angle: CGFloat) {
        cutRotatedOval(on: canvas, center: center, rx: 0.168, ry: 0.130, angle: angle)
        let paw = rotatedOvalPath(on: canvas, center: center, rx: 0.120, ry: 0.085, angle: angle)
        NSColor.black.setFill()
        paw.fill()
    }
}
