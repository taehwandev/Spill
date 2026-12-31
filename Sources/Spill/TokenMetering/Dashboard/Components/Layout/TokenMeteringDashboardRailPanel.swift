import SwiftUI

struct TokenMeteringDashboardRailPanel<Content: View>: View {
    let title: String
    let infoTitle: String?
    let infoDetail: String?
    let content: Content

    init(
        title: String,
        infoTitle: String? = nil,
        infoDetail: String? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.infoTitle = infoTitle
        self.infoDetail = infoDetail
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 6) {
                Text(title.uppercased())
                    .font(.system(size: 10, weight: .black))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                if let infoTitle, let infoDetail {
                    TokenMeteringInfoButton(title: infoTitle, detail: infoDetail)
                }
            }

            content
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.card, style: .continuous)
                .fill(SpillSurfaceStyle.Surface.railCardFill)
        )
        .overlay {
            RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.card, style: .continuous)
                .stroke(
                    SpillSurfaceStyle.Border.cardStroke(),
                    lineWidth: SpillSurfaceStyle.Border.hairlineWidth
                )
        }
        .shadow(
            color: SpillSurfaceStyle.Shadow.cardColor,
            radius: SpillSurfaceStyle.Shadow.cardRadius,
            x: 0,
            y: SpillSurfaceStyle.Shadow.cardYOffset
        )
    }
}
