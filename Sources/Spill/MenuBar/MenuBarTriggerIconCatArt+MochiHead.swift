import AppKit

// MARK: - Head shape for the peeking cat

extension MenuBarTriggerIconCatArt {
    /// Plump mochi-cheeked kitten head with a gently domed forehead, distinct
    /// angled cat ears with softly rounded tips, narrow temples, and wide
    /// rounded cheeks so it reads unmistakably as a cat.
    static func mochiCatHeadContour(
        on canvas: CharacterCanvas,
        earTwitch: CGFloat,
        topY: CGFloat,
        foreheadY: CGFloat,
        templeY: CGFloat,
        cheekY: CGFloat,
        chinY: CGFloat,
        cheekHalfWidth: CGFloat,
        templeHalfWidth: CGFloat,
        earTipX: CGFloat,
        earInnerX: CGFloat,
        pivot: CGPoint,
        angle: CGFloat,
        offset: CGPoint
    ) -> NSBezierPath {
        let pt = { (x: CGFloat, y: CGFloat) -> NSPoint in
            canvas.point(transform(CGPoint(x: x, y: y), pivot: pivot, angle: angle, offset: offset))
        }

        let leftInnerRootX = 0.50 - earInnerX
        let rightInnerRootX = 0.50 + earInnerX
        let earInnerRootY = foreheadY + 0.022
        let leftTipX = 0.50 - earTipX
        let rightTipX = 0.50 + earTipX + earTwitch * 0.050
        let rightTipY = topY + earTwitch * 0.068
        let leftTempleX = 0.50 - templeHalfWidth
        let rightTempleX = 0.50 + templeHalfWidth
        let leftCheekX = 0.50 - cheekHalfWidth
        let rightCheekX = 0.50 + cheekHalfWidth

        let path = NSBezierPath()
        path.move(to: pt(leftInnerRootX, earInnerRootY))
        path.curve(
            to: pt(rightInnerRootX, earInnerRootY),
            controlPoint1: pt(0.50 - earInnerX * 0.42, foreheadY - 0.014),
            controlPoint2: pt(0.50 + earInnerX * 0.42, foreheadY - 0.014)
        )
        path.curve(
            to: pt(rightTipX, rightTipY),
            controlPoint1: pt(rightInnerRootX + 0.048 + earTwitch * 0.020, earInnerRootY - 0.068 + earTwitch * 0.028),
            controlPoint2: pt(rightTipX - 0.050, rightTipY - 0.010)
        )
        path.curve(
            to: pt(rightTempleX, templeY),
            controlPoint1: pt(rightTipX + 0.046, rightTipY + 0.018),
            controlPoint2: pt(rightTempleX + 0.008, (rightTipY + templeY) * 0.52)
        )
        path.curve(
            to: pt(rightCheekX, cheekY),
            controlPoint1: pt(rightCheekX - 0.008, templeY + (cheekY - templeY) * 0.35),
            controlPoint2: pt(rightCheekX + 0.006, cheekY - (cheekY - templeY) * 0.38)
        )
        path.curve(
            to: pt(0.50, chinY),
            controlPoint1: pt(rightCheekX + 0.004, cheekY + (chinY - cheekY) * 0.72),
            controlPoint2: pt(0.50 + cheekHalfWidth * 0.56, chinY)
        )
        path.curve(
            to: pt(leftCheekX, cheekY),
            controlPoint1: pt(0.50 - cheekHalfWidth * 0.56, chinY),
            controlPoint2: pt(leftCheekX - 0.004, cheekY + (chinY - cheekY) * 0.72)
        )
        path.curve(
            to: pt(leftTempleX, templeY),
            controlPoint1: pt(leftCheekX - 0.006, cheekY - (cheekY - templeY) * 0.38),
            controlPoint2: pt(leftCheekX + 0.008, templeY + (cheekY - templeY) * 0.35)
        )
        path.curve(
            to: pt(leftTipX, topY),
            controlPoint1: pt(leftTempleX - 0.008, (topY + templeY) * 0.52),
            controlPoint2: pt(leftTipX - 0.046, topY + 0.018)
        )
        path.curve(
            to: pt(leftInnerRootX, earInnerRootY),
            controlPoint1: pt(leftTipX + 0.050, topY - 0.010),
            controlPoint2: pt(leftInnerRootX - 0.048, earInnerRootY - 0.068)
        )
        path.close()
        return path
    }
}
