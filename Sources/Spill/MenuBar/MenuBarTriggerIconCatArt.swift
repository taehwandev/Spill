import AppKit

/// The four cats for the menu bar trigger, drawn as monochrome template glyphs
/// so AppKit tints them like the SF Symbols beside them. Each cat is drawn for
/// a `phase` of one motion loop; `TriggerIconMotion` picks the short stretches
/// of that loop the menu bar actually plays.
@MainActor
enum MenuBarTriggerIconCatArt {
    static func draw(_ style: MenuBarTriggerIconStyle, on canvas: CharacterCanvas, phase: CGFloat) {
        switch style {
        case .catLine:
            drawLineCat(on: canvas, phase: phase)
        case .catSleeping:
            drawSleepingCat(on: canvas, phase: phase)
        case .catPeeking:
            drawPeekingCat(on: canvas, phase: wrapPhase(phase))
        case .catWalking:
            drawTrottingCat(on: canvas, phase: wrapPhase(phase))
        }
    }

    static func wrapPhase(_ phase: CGFloat) -> CGFloat {
        let remainder = phase.truncatingRemainder(dividingBy: 1)
        return remainder < 0 ? remainder + 1 : remainder
    }

    /// Rotates in the y-down unit space the cats are described in, so a
    /// positive angle turns clockwise on screen.
    static func rotate(_ point: CGPoint, around center: CGPoint, by angle: CGFloat) -> CGPoint {
        let dx = point.x - center.x
        let dy = point.y - center.y
        return CGPoint(
            x: center.x + dx * cos(angle) - dy * sin(angle),
            y: center.y + dx * sin(angle) + dy * cos(angle)
        )
    }
}
