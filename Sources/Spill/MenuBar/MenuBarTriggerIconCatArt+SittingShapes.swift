import AppKit

// MARK: - Shapes and timing for the line and sleeping cats

extension MenuBarTriggerIconCatArt {
    typealias Curve = (to: CGPoint, control1: CGPoint, control2: CGPoint)

    static func smoothPath(
        on canvas: CharacterCanvas, start: CGPoint, curves: [Curve], closed: Bool = true
    ) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: canvas.point(start))
        for curve in curves {
            path.curve(
                to: canvas.point(curve.to),
                controlPoint1: canvas.point(curve.control1),
                controlPoint2: canvas.point(curve.control2)
            )
        }
        if closed {
            path.close()
        }
        path.lineJoinStyle = .round
        return path
    }

    /// One outline for head and ears, with rounded ear tips. `leftEar` and
    /// `rightEar` (0...1) turn that whole ear outward around its root.
    static func catHead(
        on canvas: CharacterCanvas, center: CGPoint, rx: CGFloat, ry: CGFloat,
        leftEar: CGFloat = 0, rightEar: CGFloat = 0
    ) -> NSBezierPath {
        func at(_ side: CGFloat, _ x: CGFloat, _ y: CGFloat, twitch: CGFloat = 0) -> CGPoint {
            let turned = rotate(CGPoint(x: x, y: y), around: CGPoint(x: 0.62, y: -0.60), by: twitch * 0.30)
            return CGPoint(x: center.x + side * turned.x * rx, y: center.y + turned.y * ry)
        }
        let r = rightEar
        let l = leftEar
        return smoothPath(on: canvas, start: at(1, 0, -0.72), curves: [
            (at(1, 0.28, -0.69), at(1, 0.10, -0.72), at(1, 0.19, -0.71)),
            (at(1, 0.70, -1.16, twitch: r), at(1, 0.42, -0.86), at(1, 0.57, -1.07, twitch: r)),
            (at(1, 0.91, -1.10, twitch: r), at(1, 0.80, -1.23, twitch: r), at(1, 0.90, -1.23, twitch: r)),
            (at(1, 0.93, -0.36), at(1, 0.93, -0.90, twitch: r), at(1, 0.96, -0.62)),
            (at(1, 1.00, 0.18), at(1, 0.98, -0.18), at(1, 1.00, -0.02)),
            (at(1, 0, 1.00), at(1, 1.00, 0.72), at(1, 0.56, 1.00)),
            (at(-1, 1.00, 0.18), at(-1, 0.56, 1.00), at(-1, 1.00, 0.72)),
            (at(-1, 0.93, -0.36), at(-1, 1.00, -0.02), at(-1, 0.98, -0.18)),
            (at(-1, 0.91, -1.10, twitch: l), at(-1, 0.96, -0.62), at(-1, 0.93, -0.90, twitch: l)),
            (at(-1, 0.70, -1.16, twitch: l), at(-1, 0.90, -1.23, twitch: l), at(-1, 0.80, -1.23, twitch: l)),
            (at(-1, 0.28, -0.69), at(-1, 0.57, -1.07, twitch: l), at(-1, 0.42, -0.86)),
            (at(-1, 0, -0.72), at(-1, 0.19, -0.71), at(-1, 0.10, -0.72)),
        ])
    }

    /// Runs `draw` in erasing mode, so it punches through to the menu bar.
    static func cut(_ draw: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current?.compositingOperation = .clear
        draw()
    }

    /// Erases a band along `path` to separate a part from what lies behind.
    static func cutOutline(_ path: NSBezierPath, width: CGFloat, on canvas: CharacterCanvas) {
        cut { canvas.strokeLimb(path, width: width) }
    }

    /// Eases 0 → 1 → 0 inside the window and is 0 outside it. `hold` is the
    /// share of the window spent at 1.
    static func pulse(_ phase: CGFloat, from: CGFloat, to: CGFloat, hold: CGFloat = 0) -> CGFloat {
        guard phase > from, phase < to else { return 0 }
        let t = (phase - from) / (to - from)
        let ramp = (1 - hold) / 2
        let edge = min(min(t, 1 - t) / ramp, 1)
        return edge * edge * (3 - 2 * edge)
    }

    /// Wide enough that a full-speed loop still lands a frame inside it.
    static func isBlinking(_ phase: CGFloat, at start: CGFloat) -> Bool {
        phase > start && phase < start + 0.045
    }
}
