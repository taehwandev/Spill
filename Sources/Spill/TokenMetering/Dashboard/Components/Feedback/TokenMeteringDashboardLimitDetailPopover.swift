import SwiftUI

/// Every limit reading of one tool, including those past the three the
/// sidebar spells out.
struct TokenMeteringDashboardLimitDetailPopover: View {
    let group: TokenMeteringDashboardLimitsPresentation.ToolGroup
    let presentation: TokenMeteringDashboardLimitsPresentation

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(group.tool.dashboardLabel(language: presentation.language))
                .font(.system(size: 12, weight: .semibold))

            if group.snapshots.isEmpty {
                Text(TokenMeteringL10n.text(.limitsNoReading, language: presentation.language))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            ForEach(group.snapshots, id: \.limitKey) { snapshot in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        TokenUsageLimitRing(snapshot: snapshot, diameter: 12)
                        Text(presentation.detailTitle(for: snapshot, in: group))
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                    }
                    if let resetsAt = snapshot.resetsAt {
                        Text(TokenMeteringL10n.limitsResetsAt(
                            presentation.resetStamp(for: resetsAt),
                            language: presentation.language
                        ))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 20)
                    }
                }
                .help(presentation.chipTooltip(for: snapshot))
            }
        }
        .padding(12)
        .frame(minWidth: 190, alignment: .leading)
    }
}
