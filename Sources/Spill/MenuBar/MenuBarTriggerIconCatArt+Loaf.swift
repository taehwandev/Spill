import CoreGraphics

extension MenuBarTriggerIconCatArt {
    /// 식빵 모찌: a plump loaf that flicks its right ear, breathes once, and smiles.
    static func drawLoaf(on canvas: CatCanvas, motion: Motion) {
        let breath = -motion.envelope * 0.018
        let flick = motion.swing * 0.032
        let earX = flick * 0.9
        let earY = abs(flick) * 0.7

        canvas.fill(p(0.37, 0.25 + breath), [
            // Right ear
            (p(0.43, 0.24 + breath), p(0.48 + earX * 0.5, 0.14 + breath + earY), p(0.55 + earX, 0.15 + breath + earY)),
            (p(0.61 + earX, 0.16 + breath + earY), p(0.65 + earX * 0.4, 0.26 + breath), p(0.66, 0.34 + breath)),
            // Back
            (p(0.82, 0.30 + breath * 1.3), p(1.03, 0.35 + breath), p(1.14, 0.56 + breath * 0.5)),
            (p(1.21, 0.70), p(1.19, 0.91), p(0.99, 0.92)),
            (p(0.77, 0.93), p(0.40, 0.93), p(0.22, 0.91)),
            (p(0.08, 0.89), p(0.06, 0.69), p(0.09, 0.53 + breath * 0.5)),
            (p(0.10, 0.43 + breath * 0.7), p(0.11, 0.33 + breath), p(0.14, 0.25 + breath)),
            // Left ear
            (p(0.17, 0.16 + breath), p(0.24, 0.14 + breath), p(0.30, 0.22 + breath)),
            (p(0.33, 0.25 + breath), p(0.35, 0.25 + breath), p(0.37, 0.25 + breath)),
        ])

        // Tucked tail
        let tail = motion.envelope * 0.015
        canvas.cut(
            p(1.06, 0.69 - tail),
            [(p(1.02, 0.78 - tail * 0.5), p(0.87, 0.82), p(0.74, 0.78 - tail * 0.4))],
            width: 0.048
        )

        // Sleepy eyes that curve up into a smile.
        let eyeY = 0.55 + breath * 0.6
        let bend = 0.052 - motion.envelope * 0.092
        canvas.eye(from: 0.20, to: 0.31, y: eyeY, bend: bend, width: 0.038)
        canvas.eye(from: 0.44, to: 0.55, y: eyeY, bend: bend, width: 0.038)
    }
}
