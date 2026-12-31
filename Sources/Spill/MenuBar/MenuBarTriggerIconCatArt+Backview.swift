import CoreGraphics

extension MenuBarTriggerIconCatArt {
    /// 뒷모습 살랑: a pear-shaped back, no face, swishing a thick S tail.
    static func drawBackview(on canvas: CatCanvas, motion: Motion) {
        let tip = motion.swing * 0.105
        let middle = motion.swing * 0.050
        let lift = abs(motion.swing) * 0.02
        let perk = motion.envelope * 0.022
        // Keeps the swishing tail inside the right edge.
        func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { p(x - 0.025, y) }

        canvas.fill(q(0.51, 0.18), [
            // Right ear
            (q(0.57, 0.17), q(0.64, 0.08 - perk * 0.4), q(0.72 + perk * 0.8, 0.10 + perk * 0.5)),
            (q(0.78 + perk * 0.7, 0.12 + perk * 0.5), q(0.80, 0.23), q(0.79, 0.32)),
            // Cheek and hip
            (q(0.82, 0.41), q(0.78, 0.47), q(0.79, 0.51)),
            (q(0.89, 0.59), q(0.92, 0.72), q(0.89, 0.81)),
            // Tail
            (q(1.00 + middle * 0.4, 0.80), q(1.08 + middle, 0.71), q(1.08 + middle, 0.56)),
            (q(1.08 + middle * 0.8, 0.46), q(1.02 + tip * 0.8, 0.39), q(1.06 + tip, 0.31 + lift)),
            (q(1.10 + tip, 0.23 + lift), q(1.21 + tip, 0.27 + lift), q(1.21 + tip * 0.9, 0.38)),
            (q(1.21 + middle, 0.49), q(1.24 + middle * 0.7, 0.62), q(1.18 + middle * 0.4, 0.76)),
            (q(1.11, 0.90), q(0.94, 0.94), q(0.74, 0.93)),
            // Base and left hip
            (q(0.57, 0.94), q(0.36, 0.94), q(0.23, 0.90)),
            (q(0.11, 0.84), q(0.11, 0.63), q(0.23, 0.51)),
            (q(0.24, 0.47), q(0.20, 0.41), q(0.23, 0.32)),
            // Left ear
            (q(0.22, 0.23), q(0.24, 0.12), q(0.30, 0.10)),
            (q(0.38, 0.08), q(0.45, 0.17), q(0.51, 0.18)),
        ])
    }
}
