import AppKit

// MARK: - Sleeping cat

extension MenuBarTriggerIconCatArt {
    /// Curled up asleep. Two slow breaths per loop, one ear flick and one
    /// flick of the tail tip.
    static func drawSleepingCat(on canvas: CharacterCanvas, phase: CGFloat) {
        let breath = (1 - cos(2 * .pi * 2 * phase)) / 2
        let top = 0.27 - breath * 0.07

        // The back swells upward while the belly stays on the ground.
        smoothPath(on: canvas, start: CGPoint(x: 0.63, y: top), curves: [
            (CGPoint(x: 0.97, y: 0.65), CGPoint(x: 0.84, y: top), CGPoint(x: 0.97, y: top + 0.17)),
            (CGPoint(x: 0.63, y: 0.93), CGPoint(x: 0.97, y: 0.84), CGPoint(x: 0.84, y: 0.93)),
            (CGPoint(x: 0.30, y: 0.66), CGPoint(x: 0.44, y: 0.93), CGPoint(x: 0.30, y: 0.83)),
            (CGPoint(x: 0.63, y: top), CGPoint(x: 0.30, y: top + 0.16), CGPoint(x: 0.44, y: top)),
        ]).fill()

        let head = catHead(
            on: canvas, center: CGPoint(x: 0.325, y: 0.645 - breath * 0.012), rx: 0.29, ry: 0.255,
            leftEar: pulse(phase, from: 0.56, to: 0.64) + pulse(phase, from: 0.64, to: 0.72)
        )
        cutOutline(head, width: 0.065, on: canvas)
        head.fill()

        let flick = pulse(phase, from: 0.80, to: 0.96)
        let tail = smoothPath(on: canvas, start: CGPoint(x: 0.90, y: 0.77), curves: [
            (CGPoint(x: 0.47 + flick * 0.02, y: 0.90 - flick * 0.065),
             CGPoint(x: 0.82, y: 0.93), CGPoint(x: 0.63, y: 0.915)),
        ], closed: false)
        cutOutline(tail, width: 0.21, on: canvas)
        canvas.strokeLimb(tail, width: 0.11)

        cut {
            for x: CGFloat in [0.205, 0.445] {
                let y = 0.65 - breath * 0.012
                let lid = smoothPath(on: canvas, start: CGPoint(x: x - 0.065, y: y), curves: [
                    (CGPoint(x: x + 0.065, y: y), CGPoint(x: x - 0.035, y: y + 0.065), CGPoint(x: x + 0.035, y: y + 0.065)),
                ], closed: false)
                canvas.strokeLimb(lid, width: 0.055)
            }
        }
    }
}
