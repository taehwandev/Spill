import SwiftUI

/// Change against the previous comparable period. Neutral on purpose: more or
/// fewer tokens is neither good nor bad, so the arrow carries the direction.
struct TokenMeteringDashboardDeltaBadge: View {
    let comparison: (delta: Int, percentage: Double)

    var body: some View {
        let isIncrease = comparison.delta >= 0
        HStack(spacing: 3) {
            Image(systemName: isIncrease ? "arrow.up.right" : "arrow.down.right")
                .font(.system(size: 10, weight: .bold))
            Text(String(format: "%.0f%%", abs(comparison.percentage)))
                .font(.system(size: 10.5, weight: .bold))
                .monospacedDigit()
        }
        .foregroundStyle(Color.primary.opacity(0.76))
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(Color.primary.opacity(0.06), in: Capsule())
        .overlay {
            Capsule()
                .stroke(Color.primary.opacity(0.11), lineWidth: 0.5)
        }
        .fixedSize()
    }
}
