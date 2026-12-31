import AppKit

/// CoreGraphics vector canvas for the four color menu bar kittens (K1-K4).
struct KittenDrawing {
    let g: CGContext
    let pose: MenuBarTriggerIconKittenRenderer.Pose
    let ink = 0x482f36
    let cream = 0xfff4db
    let gold = 0xffb049
    let gray = 0xacb7d1
    let pink = 0xff8794
    let white = 0xfffdf6
    let coal = 0x29202b

    var fur: Int {
        switch pose {
        case .cream: return cream
        case .cheese: return gold
        case .gray: return gray
        case .calico: return white
        }
    }

    func color(_ c: Int) -> CGColor {
        CGColor(
            red: CGFloat(c >> 16) / 255,
            green: CGFloat((c >> 8) & 255) / 255,
            blue: CGFloat(c & 255) / 255,
            alpha: 1
        )
    }

    func paint(_ p: CGPath, _ c: Int, _ w: CGFloat = 0) {
        g.addPath(p)
        g.setFillColor(color(c))
        g.setStrokeColor(color(ink))
        g.setLineWidth(w)
        g.drawPath(using: w == 0 ? .fill : .fillStroke)
    }

    func dot(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ b: CGFloat, _ c: Int, _ w: CGFloat = 0) {
        paint(
            CGPath(ellipseIn: CGRect(x: x - a, y: y - b, width: 2 * a, height: 2 * b), transform: nil),
            c,
            w
        )
    }

    func curve(_ v: [CGFloat]) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: v[0], y: v[1]))
        for i in stride(from: 2, to: v.count, by: 6) {
            p.addCurve(
                to: CGPoint(x: v[i + 4], y: v[i + 5]),
                control1: CGPoint(x: v[i], y: v[i + 1]),
                control2: CGPoint(x: v[i + 2], y: v[i + 3])
            )
        }
        return p
    }

    func line(_ p: CGPath, _ c: Int, _ w: CGFloat) {
        g.addPath(p)
        g.setStrokeColor(color(c))
        g.setLineWidth(w)
        g.strokePath()
    }
}

extension KittenDrawing {
    func face(
        _ x: CGFloat,
        _ y: CGFloat,
        _ s: CGFloat,
        _ angle: CGFloat,
        _ shut: CGFloat,
        _ yawn: CGFloat = 0
    ) {
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: x, y: y)
        g.rotate(by: angle)
        g.scaleBy(x: s, y: s)

        let head = curve([
            -92, 0, -90, -14, -86, -16, -86, -30, -86, -90, -73, -94, -33, -57, -15, -62, 15, -62, 33,
            -57, 73, -94, 86, -90, 86, -30, 86, -16, 90, -14, 92, 0, 109, 84, -109, 84, -92, 0
        ])
        paint(head, fur, 8)
        g.saveGState()
        g.addPath(head)
        g.clip()
        if pose == .calico {
            dot(-69, -60, 65, 61, gold)
            dot(72, -63, 55, 54, 0x545061)
        }
        if pose == .cheese || pose == .gray {
            dot(0, 47, 82, 37, cream)
            for i: CGFloat in [-1, 0, 1] {
                dot(i * 23, -56, 7, i == 0 ? 26 : 19, pose == .cheese ? 0xe17a29 : 0x7c849e)
            }
        }
        g.restoreGState()
        line(head, ink, 8)

        drawFaceFeatures(shut: shut, yawn: yawn)
    }

    private func drawFaceFeatures(shut: CGFloat, yawn: CGFloat) {
        for side: CGFloat in [-1, 1] {
            g.saveGState()
            g.scaleBy(x: side, y: 1)
            paint(curve([47, -48, 72, -72, 75, -75, 74, -26, 65, -37, 56, -44, 47, -48]), pink)
            dot(65, 32, 13, 8, pink)
            if shut > 0.62 {
                line(curve([26, 9, 32, 20, 48, 20, 55, 9]), coal, 9)
            } else {
                dot(43, 9, 19, 21 * (1 - shut), coal)
                dot(37, 9 - 7 * (1 - shut), 6.6, 6.6 * (1 - shut), white)
                dot(47, 9 + 8 * (1 - shut), 2.5, 2.5 * (1 - shut), white)
            }
            g.restoreGState()
        }
        if yawn > 0.2 {
            dot(0, 31, 14, 19 * yawn, ink)
            dot(0, 31 + 8 * yawn, 7, 6 * yawn, pink)
        } else {
            line(curve([-15, 25, -14, 36, -3, 35, 0, 26, 3, 35, 14, 36, 15, 25]), coal, 7.5)
        }
        dot(0, 21, 6, 4, pink)
    }
}

extension KittenDrawing {
    func render(_ phase: CGFloat) {
        let curves = MenuBarTriggerIconKittenRenderer.MotionCurves(
            t: phase * CGFloat(MenuBarTriggerIconKittenRenderer.frameCount)
        )
        g.saveGState()
        defer { g.restoreGState() }
        g.translateBy(x: 0, y: 18)
        g.scaleBy(x: 0.1, y: -0.1)
        g.setLineCap(.round)
        g.setLineJoin(.round)

        switch pose {
        case .cream:
            face(130, 102, 1, 0.205 * curves.tilt, curves.blink)
        case .cheese:
            drawCheese(curves)
        case .gray:
            drawGray(curves)
        case .calico:
            drawCalico(curves)
        }
    }

    private func drawCheese(_ curves: MenuBarTriggerIconKittenRenderer.MotionCurves) {
        let px = 140 + 52 * curves.lift + 10 * curves.sway
        let py = 155 - 58 * curves.lift + 6 * curves.sway
        dot(111, 131, 54, 38, fur, 8)
        dot(110, 139, 31, 27, cream)
        dot(81, 155, 22, 14, cream, 7)
        let arm = curve([152, 129, 169, 135, px - 5, py + 20, px, py])
        line(arm, ink, 24 + 22 * curves.lift)
        line(arm, fur, 12 + 20 * curves.lift)
        face(104, 76, 0.79, -0.09 * curves.lift, curves.blink)
        dot(px, py, 22 + 5 * curves.lift, 14 + 12 * curves.lift, cream, 7)
        if curves.lift > 0.58 {
            dot(px, py + 5, 11, 8, pink)
            for j: CGFloat in [-1, 0, 1] {
                dot(px + j * 11, py - 10 + abs(j) * 3, 4, 4, pink)
            }
        }
    }

    private func drawGray(_ curves: MenuBarTriggerIconKittenRenderer.MotionCurves) {
        dot(157, 112, 84, 51, fur, 8)
        dot(70, 146, 28, 18, cream, 7)
        dot(111, 146, 25, 18, cream, 7)
        face(
            93,
            90 + 17 * curves.nap,
            0.81,
            -0.09 * curves.nap,
            min(1, curves.nap * 2),
            curves.yawn
        )
        let tail = curve([226, 114, 232, 151, 193, 158, 126, 150])
        line(tail, ink, 36)
        line(tail, gray, 22)
        line(curve([142, 152, 137, 152, 132, 151, 126, 150]), cream, 22)
    }

    private func drawCalico(_ curves: MenuBarTriggerIconKittenRenderer.MotionCurves) {
        let tail = curve([
            187, 99, 196, 53, 239 + 9 * curves.wiggle, 68, 220 + 14 * curves.wiggle, 27
        ])
        line(tail, ink, 36)
        line(tail, gold, 22)
        dot(162, 111 - 10 * curves.lift + 6 * curves.wiggle, 58, 46, fur, 8)
        dot(188, 92 - 10 * curves.lift + 6 * curves.wiggle, 23, 17, gold)
        face(94 + 4 * curves.wiggle, 91 + 10 * curves.lift, 0.86, 0.12 * curves.wiggle, curves.blink)
        for j: CGFloat in [-1, 1] {
            dot(93 + j * 47, 150 + j * 5 * curves.wiggle, 24, 15, white, 7)
        }
    }
}
