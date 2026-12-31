import CoreGraphics

extension MenuBarTriggerIconCatArt {
    /// 솜방망이 세수: a sitting cat rubbing its cheek twice with a mitten paw, eyes ^ ^.
    static func drawPawWash(on canvas: CatCanvas, motion: Motion) {
        let pawY = motion.doubleSwing * 0.042
        let pawX = -abs(motion.doubleSwing) * 0.015
        let tail = motion.swing * 0.042
        let nod = motion.envelope * 0.012

        canvas.fill(p(0.60, 0.18 + nod), [
            // Right ear
            (p(0.66, 0.17 + nod), p(0.73, 0.08 + nod), p(0.80, 0.11 + nod)),
            (p(0.86, 0.14 + nod), p(0.88, 0.24 + nod), p(0.89, 0.33 + nod)),
            // Raised paw
            (p(1.02 + pawX, 0.36 + pawY), p(1.06 + pawX, 0.50 + pawY), p(0.97 + pawX, 0.58 + pawY)),
            // Body
            (p(0.99, 0.70), p(0.96, 0.89), p(0.81, 0.92)),
            (p(0.64, 0.93), p(0.44, 0.93), p(0.31, 0.91)),
            // Curled tail
            (p(0.14, 0.88), p(0.06 + tail * 0.5, 0.74), p(0.11 + tail, 0.58)),
            (p(0.15 + tail, 0.48), p(0.26 + tail, 0.51), p(0.26 + tail * 0.5, 0.61)),
            (p(0.25, 0.69), p(0.24, 0.77), p(0.31, 0.79)),
            (p(0.27, 0.66), p(0.29, 0.54), p(0.34, 0.47 + nod)),
            (p(0.30, 0.39 + nod), p(0.31, 0.28 + nod), p(0.35, 0.21 + nod)),
            // Left ear
            (p(0.38, 0.11 + nod), p(0.45, 0.09 + nod), p(0.51, 0.15 + nod)),
            (p(0.55, 0.18 + nod), p(0.57, 0.18 + nod), p(0.60, 0.18 + nod)),
        ])

        // The cut that separates the paw from the cheek.
        canvas.cut(
            p(0.86 + pawX, 0.41 + pawY),
            [(p(0.78 + pawX, 0.47 + pawY), p(0.79 + pawX, 0.57 + pawY), p(0.90 + pawX, 0.59 + pawY))],
            width: 0.046
        )

        let eyeY = 0.41 + nod
        let bend = -(0.050 + motion.envelope * 0.012)
        canvas.eye(from: 0.44, to: 0.55, y: eyeY, bend: bend, width: 0.036)
        canvas.eye(from: 0.64, to: 0.75, y: eyeY, bend: bend, width: 0.036)
    }
}
