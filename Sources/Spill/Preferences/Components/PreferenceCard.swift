import SwiftUI

struct PreferenceCard<Content: View>: View {
    let title: String
    let symbolName: String
    let iconColor: Color
    let content: Content

    init(title: String, symbolName: String, iconColor: Color, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbolName = symbolName
        self.iconColor = iconColor
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.badge, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [iconColor, iconColor.opacity(0.78)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .shadow(color: iconColor.opacity(0.3), radius: 3, x: 0, y: 1.5)

                    Image(systemName: symbolName)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 22, height: 22)

                Text(title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.primary)
            }
            .padding(.bottom, 2)

            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.card, style: .continuous)
                .fill(SpillSurfaceStyle.Surface.cardFill)
        )
        .shadow(
            color: SpillSurfaceStyle.Shadow.cardColor,
            radius: SpillSurfaceStyle.Shadow.cardRadius,
            x: 0,
            y: SpillSurfaceStyle.Shadow.cardYOffset
        )
        .overlay {
            RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.card, style: .continuous)
                .stroke(
                    SpillSurfaceStyle.Border.cardStroke(),
                    lineWidth: SpillSurfaceStyle.Border.hairlineWidth
                )
        }
    }
}
