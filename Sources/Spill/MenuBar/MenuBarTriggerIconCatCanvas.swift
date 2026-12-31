import AppKit

/// Drawing helpers for the menu bar cats. A cat is described in units of the icon height with
/// y pointing down, on a 23:18 canvas, so x runs to about 1.28. This maps that space onto the
/// AppKit context, whose y points up.
///
/// The cats are template glyphs: only alpha matters, so the silhouette is drawn in black, the
/// face is cut out of it, and AppKit tints the result to the menu bar.
@MainActor
struct CatCanvas {
    /// One cubic segment: two control points and the end point.
    typealias Segment = (CGPoint, CGPoint, CGPoint)

    let height: CGFloat
    /// True when one point is one pixel. Thin cuts would blur there, so they are redrawn to
    /// the pixel grid or widened.
    let isPixelFitted: Bool

    func point(_ unit: CGPoint) -> NSPoint {
        NSPoint(x: unit.x * height, y: (1 - unit.y) * height)
    }

    private func path(_ start: CGPoint, _ segments: [Segment]) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: point(start))
        for (control1, control2, end) in segments {
            path.curve(to: point(end), controlPoint1: point(control1), controlPoint2: point(control2))
        }
        return path
    }

    func fill(_ start: CGPoint, _ segments: [Segment]) {
        let silhouette = path(start, segments)
        silhouette.close()
        NSColor.black.setFill()
        silhouette.fill()
    }

    /// Cuts a round-capped line out of what is already drawn.
    func cut(_ start: CGPoint, _ segments: [Segment], width: CGFloat) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current?.compositingOperation = .clear
        let line = path(start, segments)
        line.lineWidth = isPixelFitted ? max(width * height, 1.15) : width * height
        line.lineCapStyle = .round
        line.lineJoinStyle = .round
        NSColor.black.setStroke()
        line.stroke()
    }

    /// One eye, three quarters of the way to its control points at its middle. `bend` is the
    /// control points' offset below the ends: positive is a closed ᴗ, negative a happy ^.
    ///
    /// Pixel fitted, the eye is three whole pixels: ᴗ, ^, or a flat line in between.
    func eye(from left: CGFloat, to right: CGFloat, y: CGFloat, bend: CGFloat, width: CGFloat) {
        guard isPixelFitted else {
            let inset = (right - left) * 3 / 11
            cut(
                CGPoint(x: left, y: y),
                [(
                    CGPoint(x: left + inset, y: y + bend),
                    CGPoint(x: right - inset, y: y + bend),
                    CGPoint(x: right, y: y)
                )],
                width: width
            )
            return
        }

        let column = ((left + right) / 2 * height - 1.5).rounded()
        let depth = bend * 0.75 * height
        let direction: CGFloat = abs(depth) < 0.3 ? 0 : (depth > 0 ? 1 : -1)
        // The row the two ends sit on, counted from the top.
        let row = (y * height + depth / 2 - direction / 2).rounded(.down)
        for (offset, drop) in [(0, 0), (1, direction), (2, 0)] as [(CGFloat, CGFloat)] {
            NSRect(x: column + offset, y: height - row - drop - 1, width: 1, height: 1)
                .fill(using: .clear)
        }
    }
}
