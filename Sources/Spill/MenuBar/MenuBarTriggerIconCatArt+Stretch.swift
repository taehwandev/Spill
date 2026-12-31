import CoreGraphics

extension MenuBarTriggerIconCatArt {
    /// 엉덩이 기지개: chest down, paws forward, rump and curled tail up.
    static func drawStretch(on canvas: CatCanvas, motion: Motion) {
        let dip = motion.envelope * 0.032
        let reach = -motion.envelope * 0.025
        let lift = -motion.envelope * 0.034
        let curl = -motion.envelope * 0.045
        func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { p(x + 0.025, y) }

        canvas.fill(q(0.37, 0.52 + dip), [
            // Inner ear
            (q(0.40, 0.45 + dip), q(0.45, 0.40 + dip), q(0.50, 0.43 + dip)),
            (q(0.55, 0.45 + dip), q(0.56, 0.53 + dip), q(0.59, 0.56 + dip)),
            // Back up to the rump
            (q(0.70, 0.60 + dip * 0.9), q(0.78, 0.37 + lift * 0.5), q(0.94, 0.34 + lift)),
            // Curled tail
            (q(0.97, 0.24 + lift), q(0.94 + curl * 0.6, 0.14 + lift), q(0.85 + curl, 0.15 + lift * 0.8)),
            (q(0.78 + curl, 0.16 + lift * 0.8), q(0.77 + curl, 0.06 + lift), q(0.87 + curl * 0.5, 0.06 + lift)),
            (q(1.01, 0.06 + lift), q(1.09, 0.18 + lift), q(1.08, 0.34 + lift)),
            // Hind leg
            (q(1.15, 0.41 + lift * 0.8), q(1.19, 0.51 + lift * 0.5), q(1.18, 0.63 + lift * 0.3)),
            (q(1.17, 0.76), q(1.14, 0.88), q(1.09, 0.92)),
            (q(1.04, 0.94), q(0.95, 0.93), q(0.94, 0.86)),
            (q(0.93, 0.78), q(0.93, 0.71 + lift * 0.3), q(0.86, 0.69 + lift * 0.3)),
            // Belly down to the floor
            (q(0.72, 0.69 + dip * 0.5), q(0.62, 0.83 + dip * 0.4), q(0.48, 0.91)),
            // Front paws
            (q(0.34 + reach * 0.5, 0.93), q(0.12 + reach, 0.93), q(0.06 + reach, 0.89)),
            (q(0.02 + reach, 0.85), q(0.04 + reach, 0.77), q(0.13 + reach * 0.6, 0.77)),
            (q(0.18, 0.77 + dip * 0.3), q(0.21, 0.76 + dip * 0.5), q(0.22, 0.74 + dip * 0.7)),
            // Head tucked low
            (q(0.14, 0.69 + dip), q(0.14, 0.56 + dip), q(0.22, 0.49 + dip)),
            // Outer ear
            (q(0.24, 0.42 + dip), q(0.29, 0.40 + dip), q(0.34, 0.47 + dip)),
            (q(0.35, 0.50 + dip), q(0.36, 0.51 + dip), q(0.37, 0.52 + dip)),
        ])
    }
}
