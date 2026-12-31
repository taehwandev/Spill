import AppKit

// MARK: - Line cat

extension MenuBarTriggerIconCatArt {
    /// A sitting cat drawn with one even, round-capped line. The tail
    /// sways three times per loop.
    static func drawLineCat(on canvas: CharacterCanvas, phase: CGFloat) {
        let width: CGFloat = 0.085
        let sway = sin(2 * .pi * 3 * phase)

        let body = smoothPath(on: canvas, start: CGPoint(x: 0.19, y: 0.49), curves: [
            (CGPoint(x: 0.17, y: 0.80), CGPoint(x: 0.19, y: 0.60), CGPoint(x: 0.16, y: 0.68)),
            (CGPoint(x: 0.29, y: 0.93), CGPoint(x: 0.17, y: 0.89), CGPoint(x: 0.21, y: 0.93)),
            (CGPoint(x: 0.55, y: 0.93), CGPoint(x: 0.38, y: 0.93), CGPoint(x: 0.47, y: 0.93)),
            (CGPoint(x: 0.57, y: 0.48), CGPoint(x: 0.76, y: 0.91), CGPoint(x: 0.75, y: 0.60)),
        ], closed: false)
        canvas.strokeLimb(body, width: width)

        let tail = smoothPath(on: canvas, start: CGPoint(x: 0.55, y: 0.93), curves: [
            (CGPoint(x: 0.87 + sway * 0.055, y: 0.52 + sway * 0.02),
             CGPoint(x: 0.90, y: 0.96), CGPoint(x: 0.96 + sway * 0.02, y: 0.72)),
        ], closed: false)
        canvas.strokeLimb(tail, width: width)

        let head = catHead(
            on: canvas, center: CGPoint(x: 0.37, y: 0.34), rx: 0.255, ry: 0.225,
            rightEar: pulse(phase, from: 0.70, to: 0.82)
        )
        // The body line must not show through the face.
        cut { head.fill() }
        canvas.strokeLimb(head, width: width)

        let blinking = isBlinking(phase, at: 0.45)
        for x: CGFloat in [0.275, 0.465] {
            canvas.oval(center: CGPoint(x: x, y: 0.355), rx: 0.048, ry: blinking ? 0.018 : 0.055).fill()
        }
    }
}
