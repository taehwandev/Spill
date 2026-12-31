import SwiftUI

struct TokenMeteringDashboardLoadingSessionRows: View {
    var body: some View {
        VStack(spacing: 6) {
            ForEach(0..<5, id: \.self) { index in
                TokenMeteringDashboardLoadingSessionRow(index: index)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct TokenMeteringDashboardLoadingSessionRow: View {
    let index: Int

    private let primaryWidths: [CGFloat] = [0.52, 0.64, 0.46, 0.58, 0.42]
    private let secondaryWidths: [CGFloat] = [0.28, 0.36, 0.32, 0.44, 0.30]

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                TokenMeteringDashboardPlaceholderCapsule(
                    widthRatio: primaryWidths[index % primaryWidths.count],
                    height: 11
                )
                TokenMeteringDashboardPlaceholderCapsule(
                    widthRatio: secondaryWidths[index % secondaryWidths.count],
                    height: 9
                )
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            TokenMeteringDashboardPlaceholderCapsule(widthRatio: 0.72, height: 11)
                .frame(width: 58)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .background(
            Color.primary.opacity(0.025),
            in: RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.control, style: .continuous)
        )
    }
}
