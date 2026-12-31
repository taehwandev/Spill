import SwiftUI

/// The one card surface of the dashboard workspace.
struct TokenMeteringDashboardCardSurface: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.card, style: .continuous)
                    .fill(SpillSurfaceStyle.Surface.cardFill)
            )
            .overlay {
                RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.card, style: .continuous)
                    .stroke(SpillSurfaceStyle.Border.cardStroke(), lineWidth: SpillSurfaceStyle.Border.hairlineWidth)
            }
    }
}
