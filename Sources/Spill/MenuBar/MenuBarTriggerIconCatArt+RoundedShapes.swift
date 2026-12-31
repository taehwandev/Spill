import AppKit

// MARK: - Shapes and timing for the peeking and trotting cats

extension MenuBarTriggerIconCatArt {
    /// Smooth raised-cosine pulse in [0, 1] inside (start, end), zero outside.
    static func smoothPulse(_ phase: CGFloat, start: CGFloat, end: CGFloat) -> CGFloat {
        guard phase > start, phase < end, end > start else { return 0 }
        let t = (phase - start) / (end - start)
        let s = sin(.pi * t)
        return s * s
    }

    static func transform(_ point: CGPoint, pivot: CGPoint, angle: CGFloat, offset: CGPoint) -> CGPoint {
        let rotated = rotate(point, around: pivot, by: angle)
        return CGPoint(x: rotated.x + offset.x, y: rotated.y + offset.y)
    }

    static func roundedEarPath(
        on canvas: CharacterCanvas,
        leftBase: CGPoint,
        tip: CGPoint,
        rightBase: CGPoint,
        pivot: CGPoint,
        angle: CGFloat,
        offset: CGPoint
    ) -> NSBezierPath {
        let pt = { (p: CGPoint) -> NSPoint in
            canvas.point(transform(p, pivot: pivot, angle: angle, offset: offset))
        }
        let leftShoulder = CGPoint(x: tip.x + (leftBase.x - tip.x) * 0.35, y: tip.y + (leftBase.y - tip.y) * 0.25)
        let rightShoulder = CGPoint(x: tip.x + (rightBase.x - tip.x) * 0.35, y: tip.y + (rightBase.y - tip.y) * 0.25)
        let path = NSBezierPath()
        path.move(to: pt(leftBase))
        path.curve(to: pt(tip), controlPoint1: pt(leftShoulder), controlPoint2: pt(CGPoint(x: tip.x - 0.032, y: tip.y + 0.01)))
        path.curve(to: pt(rightBase), controlPoint1: pt(CGPoint(x: tip.x + 0.032, y: tip.y + 0.01)), controlPoint2: pt(rightShoulder))
        path.close()
        return path
    }

    static func rotatedOvalPath(
        on canvas: CharacterCanvas,
        center: CGPoint,
        rx: CGFloat,
        ry: CGFloat,
        angle: CGFloat
    ) -> NSBezierPath {
        let k: CGFloat = 0.55228475
        let p = { (dx: CGFloat, dy: CGFloat) -> NSPoint in
            let local = CGPoint(x: center.x + dx, y: center.y + dy)
            return canvas.point(rotate(local, around: center, by: angle))
        }
        let path = NSBezierPath()
        path.move(to: p(0, -ry))
        path.curve(to: p(rx, 0), controlPoint1: p(k * rx, -ry), controlPoint2: p(rx, -k * ry))
        path.curve(to: p(0, ry), controlPoint1: p(rx, k * ry), controlPoint2: p(k * rx, ry))
        path.curve(to: p(-rx, 0), controlPoint1: p(-k * rx, ry), controlPoint2: p(-rx, k * ry))
        path.curve(to: p(0, -ry), controlPoint1: p(-rx, -k * ry), controlPoint2: p(-k * rx, -ry))
        path.close()
        return path
    }

    static func cutRotatedOval(
        on canvas: CharacterCanvas,
        center: CGPoint,
        rx: CGFloat,
        ry: CGFloat,
        angle: CGFloat
    ) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current?.compositingOperation = .clear
        rotatedOvalPath(on: canvas, center: center, rx: rx, ry: ry, angle: angle).fill()
    }

    static func happyEyeArcPath(
        on canvas: CharacterCanvas,
        center: CGPoint,
        halfWidth: CGFloat,
        arch: CGFloat,
        angle: CGFloat
    ) -> NSBezierPath {
        let p = { (dx: CGFloat, dy: CGFloat) -> NSPoint in
            let local = CGPoint(x: center.x + dx, y: center.y + dy)
            return canvas.point(rotate(local, around: center, by: angle))
        }
        let path = NSBezierPath()
        path.move(to: p(-halfWidth, arch * 0.45))
        path.curve(
            to: p(halfWidth, arch * 0.45),
            controlPoint1: p(-halfWidth * 0.45, -arch),
            controlPoint2: p(halfWidth * 0.45, -arch)
        )
        return path
    }

    static func cutHappyEyeArc(
        on canvas: CharacterCanvas,
        center: CGPoint,
        halfWidth: CGFloat,
        arch: CGFloat,
        angle: CGFloat,
        lineWidth: CGFloat
    ) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current?.compositingOperation = .clear
        let arc = happyEyeArcPath(on: canvas, center: center, halfWidth: halfWidth, arch: arch, angle: angle)
        arc.lineWidth = lineWidth * canvas.size
        arc.lineCapStyle = .round
        arc.stroke()
    }
}
