import AppKit

/// Drawing helpers for the menu bar cats. Cats are described in
/// a unit square with y pointing down (like the droplet outline data); this
/// maps that space onto the AppKit image, whose y points up, and scales line
/// widths with the icon so a cat reads the same at every size.
///
/// The cats are template glyphs: only alpha matters, so everything is drawn
/// in black and AppKit tints it to the menu bar (white on dark, black on
/// light), exactly like the SF Symbols beside it.
@MainActor
struct CharacterCanvas {
    let size: CGFloat

    func point(_ unit: CGPoint) -> NSPoint {
        NSPoint(x: unit.x * size, y: (1 - unit.y) * size)
    }

    /// An ellipse wound clockwise on screen, the same way every time,
    /// so overlapping parts merge under the non-zero rule instead of
    /// cancelling into holes.
    func oval(center: CGPoint, rx: CGFloat, ry: CGFloat) -> NSBezierPath {
        let k: CGFloat = 0.55228475
        let p = { (dx: CGFloat, dy: CGFloat) -> NSPoint in
            self.point(CGPoint(x: center.x + dx, y: center.y + dy))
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

    /// Fills every part as one solid shape.
    func fillSilhouette(_ parts: [NSBezierPath]) {
        let silhouette = NSBezierPath()
        parts.forEach { silhouette.append($0) }
        silhouette.windingRule = .nonZero
        NSColor.black.setFill()
        silhouette.fill()
    }

    /// A round-capped line in glyph color.
    func strokeLimb(_ path: NSBezierPath, width: CGFloat) {
        NSColor.black.setStroke()
        path.lineWidth = width * size
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.stroke()
    }
}
