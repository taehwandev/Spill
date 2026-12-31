import AppKit

// MARK: - Trotting cat

extension MenuBarTriggerIconCatArt {
    /// Plump chibi kitten trotting happily to the right with alternating stubby
    /// legs, bouncy stride, proud upright question-mark tail, and a quick blink.
    static func drawTrottingCat(on canvas: CharacterCanvas, phase: CGFloat) {
        let stride = 2 * .pi * 6 * phase + (.pi / 3)
        let bounce = (1 - cos(2 * stride)) * 0.5 * -0.028
        let headNod = cos(2 * stride) * 0.040
        let tailAngle = sin(stride) * 0.14
        let blink = smoothPulse(phase, start: 0.58, end: 0.67)

        let bodyOffset = CGPoint(x: 0, y: bounce)
        let hip = CGPoint(x: 0.34, y: 0.67 + bounce)
        let shoulder = CGPoint(x: 0.61, y: 0.67 + bounce)

        drawTrotLeg(on: canvas, root: hip, stridePhase: stride + .pi)
        drawTrotLeg(on: canvas, root: shoulder, stridePhase: stride)
        canvas.strokeLimb(trottingTailPath(on: canvas, bounce: bounce, tailAngle: tailAngle), width: 0.094)

        let headPivot = CGPoint(x: 0.68, y: 0.48)
        let body = canvas.oval(center: CGPoint(x: 0.475, y: 0.595 + bounce), rx: 0.225, ry: 0.150)
        let chestBlend = canvas.oval(center: CGPoint(x: 0.635, y: 0.525 + bounce), rx: 0.125, ry: 0.120)
        let head = rotatedOvalPath(
            on: canvas,
            center: transform(CGPoint(x: 0.725, y: 0.425), pivot: headPivot, angle: headNod, offset: bodyOffset),
            rx: 0.182,
            ry: 0.156,
            angle: headNod
        )
        let backEar = roundedEarPath(
            on: canvas,
            leftBase: CGPoint(x: 0.575, y: 0.345),
            tip: CGPoint(x: 0.625, y: 0.145),
            rightBase: CGPoint(x: 0.715, y: 0.305),
            pivot: headPivot,
            angle: headNod,
            offset: bodyOffset
        )
        let frontEar = roundedEarPath(
            on: canvas,
            leftBase: CGPoint(x: 0.705, y: 0.305),
            tip: CGPoint(x: 0.805, y: 0.155),
            rightBase: CGPoint(x: 0.860, y: 0.355),
            pivot: headPivot,
            angle: headNod,
            offset: bodyOffset
        )
        canvas.fillSilhouette([body, chestBlend, head, backEar, frontEar])

        drawTrotLeg(on: canvas, root: hip, stridePhase: stride)
        drawTrotLeg(on: canvas, root: shoulder, stridePhase: stride + .pi)

        let eye = transform(CGPoint(x: 0.778, y: 0.415), pivot: headPivot, angle: headNod, offset: bodyOffset)
        if blink > 0.35 {
            cutHappyEyeArc(on: canvas, center: eye, halfWidth: 0.044, arch: 0.026, angle: headNod, lineWidth: 0.038)
        } else {
            cutRotatedOval(on: canvas, center: eye, rx: 0.038, ry: 0.044, angle: headNod)
        }
    }

    private static func trottingTailPath(
        on canvas: CharacterCanvas,
        bounce: CGFloat,
        tailAngle: CGFloat
    ) -> NSBezierPath {
        let base = CGPoint(x: 0.28, y: 0.57 + bounce)
        let tail = NSBezierPath()
        tail.move(to: canvas.point(base))
        tail.curve(
            to: canvas.point(rotate(CGPoint(x: 0.18, y: 0.21 + bounce), around: base, by: tailAngle)),
            controlPoint1: canvas.point(rotate(CGPoint(x: 0.12, y: 0.51 + bounce), around: base, by: tailAngle)),
            controlPoint2: canvas.point(rotate(CGPoint(x: 0.11, y: 0.27 + bounce), around: base, by: tailAngle))
        )
        tail.curve(
            to: canvas.point(rotate(CGPoint(x: 0.28, y: 0.23 + bounce), around: base, by: tailAngle)),
            controlPoint1: canvas.point(rotate(CGPoint(x: 0.22, y: 0.17 + bounce), around: base, by: tailAngle)),
            controlPoint2: canvas.point(rotate(CGPoint(x: 0.27, y: 0.18 + bounce), around: base, by: tailAngle))
        )
        return tail
    }

    private static func drawTrotLeg(on canvas: CharacterCanvas, root: CGPoint, stridePhase: CGFloat) {
        let swing = sin(stridePhase)
        let lift = max(0, cos(stridePhase))
        let foot = CGPoint(x: root.x + swing * 0.092, y: 0.895 - lift * 0.072)
        let knee = CGPoint(x: (root.x + foot.x) * 0.5 + lift * 0.025, y: (root.y + foot.y) * 0.5)
        let leg = NSBezierPath()
        leg.move(to: canvas.point(root))
        leg.curve(to: canvas.point(foot), controlPoint1: canvas.point(knee), controlPoint2: canvas.point(knee))
        canvas.strokeLimb(leg, width: 0.092)
    }
}
