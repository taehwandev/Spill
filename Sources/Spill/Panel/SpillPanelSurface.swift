import SwiftUI

enum SpillPanelSurface {
    static var cardFill: Color {
        SpillSurfaceStyle.Surface.panelCardFill(isHovered: false)
    }

    static var cardFillHovered: Color {
        SpillSurfaceStyle.Surface.panelCardFill(isHovered: true)
    }

    static func cardFill(isHovered: Bool) -> Color {
        SpillSurfaceStyle.Surface.panelCardFill(isHovered: isHovered)
    }
}
