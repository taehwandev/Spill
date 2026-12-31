import AppKit
import SwiftUI

/// Shared visual tokens unifying corner radii, card surfaces, borders,
/// shadows, and hover transitions across the Compact Panel, Token Metering
/// Dashboard, and Preferences surfaces.
enum SpillSurfaceStyle {
    static let brandTint = Color.teal

    enum Radius {
        static let card: CGFloat = 12
        static let tile: CGFloat = 10
        static let control: CGFloat = 8
        static let badge: CGFloat = 6
    }

    enum Surface {
        static var cardFill: Color {
            Color(NSColor.controlBackgroundColor).opacity(0.66)
        }

        static var railCardFill: Color {
            Color(NSColor.controlBackgroundColor).opacity(0.50)
        }

        static func panelCardFill(isHovered: Bool) -> Color {
            Color(nsColor: NSColor(name: nil) { appearance in
                if appearance.name.rawValue.lowercased().contains("dark") {
                    return NSColor(white: isHovered ? 0.17 : 0.13, alpha: isHovered ? 0.70 : 0.55)
                }
                return NSColor(white: 1.0, alpha: isHovered ? 0.94 : 0.82)
            })
        }

        static func interactiveControlFill(isHovered: Bool) -> Color {
            Color.primary.opacity(isHovered ? 0.08 : 0.04)
        }

        static var nestedFill: Color {
            Color.primary.opacity(0.03)
        }
    }

    enum Border {
        static let hairlineWidth: CGFloat = 0.6

        static func cardStroke(isHovered: Bool = false) -> LinearGradient {
            LinearGradient(
                colors: isHovered
                    ? [Color.primary.opacity(0.15), Color.primary.opacity(0.07)]
                    : [Color.primary.opacity(0.09), Color.primary.opacity(0.03)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }

        static func tintedCardStroke(tint: Color, isHovered: Bool = false) -> LinearGradient {
            LinearGradient(
                colors: isHovered
                    ? [tint.opacity(0.36), tint.opacity(0.14)]
                    : [tint.opacity(0.20), tint.opacity(0.07)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }

        static func controlStroke(isHovered: Bool = false) -> Color {
            Color.primary.opacity(isHovered ? 0.13 : 0.06)
        }
    }

    enum Shadow {
        static let cardColor = Color.black.opacity(0.035)
        static let cardRadius: CGFloat = 6
        static let cardYOffset: CGFloat = 2

        static func interactiveColor(isHovered: Bool) -> Color {
            Color.black.opacity(isHovered ? 0.05 : 0.015)
        }

        static func interactiveRadius(isHovered: Bool) -> CGFloat {
            isHovered ? 4 : 2
        }

        static func interactiveYOffset(isHovered: Bool) -> CGFloat {
            isHovered ? 2 : 1
        }
    }

    enum Hover {
        static let animation = Animation.easeOut(duration: 0.14)
    }
}
