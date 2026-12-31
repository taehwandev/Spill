import SwiftUI

struct SpillBarAITokenSummary: View {
    @ObservedObject var settings: SpillSettings
    @ObservedObject var tokenUsageDashboardStore: TokenUsageDashboardStore
    let tokenMeteringDetailAction: () -> Void
    @State private var isHovered = false

    var body: some View {
        tokenSummary
    }
}

private extension SpillBarAITokenSummary {
    private var tokenSummary: some View {
        let snapshot = tokenUsageDashboardStore.panelSummary
        let displayTotalTokens = snapshot.usageTotal(for: settings.tokenUsageInputScope)
        let visibleToolRows = visibleToolRows(from: snapshot.toolRows)
        let topTask = snapshot.taskRows.first
        let topSource = snapshot.sourceRows.first

        return Button {
            tokenMeteringDetailAction()
        } label: {
            HStack(spacing: 10) {
                statusIconBadge(symbolName: "chart.bar.xaxis", tint: SpillStatusState.active.panelTint)

                VStack(alignment: .leading, spacing: 3) {
                    tokenSummaryHeader

                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(TokenUsageDashboardSnapshot.formatTokens(displayTotalTokens))
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .monospacedDigit()

                        Text(AppL10n.text(.tokens, appLanguage: settings.appLanguage))
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)

                        Text("·")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary.opacity(0.6))

                        Text(settings.menuBarTokenDisplayMode.title(appLanguage: settings.appLanguage))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Text(tokenMeteringSubtitle(topTask: topTask, topSource: topSource, eventCount: snapshot.eventCount))
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .foregroundStyle(.secondary)

                    if snapshot.totalTokens > 0, !visibleToolRows.isEmpty {
                        toolDistributionBar(rows: visibleToolRows)
                    }
                }

                Spacer(minLength: 8)

                Label(AppL10n.text(.details, appLanguage: settings.appLanguage), systemImage: "chevron.right")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(minHeight: 66)
            .frame(maxWidth: .infinity)
            .background(tokenSummaryBackground)
            .overlay { tokenSummaryStroke }
            .shadow(
                color: SpillSurfaceStyle.Shadow.interactiveColor(isHovered: isHovered),
                radius: SpillSurfaceStyle.Shadow.interactiveRadius(isHovered: isHovered),
                y: SpillSurfaceStyle.Shadow.interactiveYOffset(isHovered: isHovered)
            )
            .animation(SpillSurfaceStyle.Hover.animation, value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .help(AppL10n.text(.openLocalTokenMeteringDetails, appLanguage: settings.appLanguage))
        .accessibilityLabel(
            AppL10n.tokenMeteringAccessibility(
                tokenCount: TokenUsageDashboardSnapshot.formatTokens(displayTotalTokens),
                appLanguage: settings.appLanguage
            )
        )
    }
}

private extension SpillBarAITokenSummary {
    private var tokenSummaryHeader: some View {
        HStack(spacing: 6) {
            Text(AppL10n.text(.tokenMetering, appLanguage: settings.appLanguage))
                .font(.system(size: 11.5, weight: .semibold))
                .lineLimit(1)

            tokenSyncBadge
        }
    }

    private var tokenSyncBadge: some View {
        Text(tokenSyncBadgeText)
            .font(.system(size: 10, weight: .bold))
            .padding(.horizontal, 6)
            .frame(height: 19)
            .foregroundStyle(tokenSyncBadgeColor)
            .background(tokenSyncBadgeColor.opacity(0.12), in: Capsule())
    }

    private var tokenSyncBadgeText: String {
        AppL10n.text(
            isPrivateUsageUploadActive ? .webSyncEnabled : .local,
            appLanguage: settings.appLanguage
        )
    }

    private var tokenSyncBadgeColor: Color {
        isPrivateUsageUploadActive ? .blue : SpillStatusState.active.panelTint
    }

    private var isPrivateUsageUploadActive: Bool {
        PrivateUsageUploadFeatureAvailability.isEnabledInCurrentBuild
            && settings.privateUsageUploadEnabled
    }

    private func visibleToolRows(from rows: [TokenUsageDashboardBarRow]) -> [TokenUsageDashboardBarRow] {
        rows.filter { row in
            guard let tool = TokenUsageAITool(rawValue: row.id.lowercased()) else {
                return true
            }
            return settings.isTokenUsageAIToolVisible(tool)
        }
    }
}

private extension SpillBarAITokenSummary {
    private var tokenSummaryBackground: some View {
        ZStack {
            RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.card, style: .continuous)
                .fill(SpillPanelSurface.cardFill(isHovered: isHovered))
            LinearGradient(
                colors: [
                    SpillStatusState.active.panelTint.opacity(isHovered ? 0.09 : 0.05),
                    Color.blue.opacity(isHovered ? 0.05 : 0.02)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.card, style: .continuous))
    }

    private var tokenSummaryStroke: some View {
        RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.card, style: .continuous)
            .stroke(
                SpillSurfaceStyle.Border.tintedCardStroke(
                    tint: SpillStatusState.active.panelTint,
                    isHovered: isHovered
                ),
                lineWidth: SpillSurfaceStyle.Border.hairlineWidth
            )
    }

    @ViewBuilder
    private func toolDistributionBar(rows: [TokenUsageDashboardBarRow]) -> some View {
        let activeTools = rows.filter { $0.ratio > 0 }
        let visibleRatioTotal = activeTools.reduce(0) { $0 + $1.ratio }
        if !activeTools.isEmpty {
            GeometryReader { barGeo in
                HStack(spacing: 2) {
                    ForEach(activeTools) { row in
                        let color = toolColor(for: row.id)
                        let normalizedRatio = visibleRatioTotal > 0 ? row.ratio / visibleRatioTotal : row.ratio
                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [color, color.opacity(0.75)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: Swift.max(CGFloat(2), (barGeo.size.width - CGFloat((activeTools.count - 1) * 2)) * CGFloat(normalizedRatio)))
                    }
                }
            }
            .frame(height: 3.5)
            .padding(.top, 2)
        }
    }
}

private extension SpillBarAITokenSummary {
    private func tokenMeteringSubtitle(
        topTask: TokenUsageDashboardBarRow?,
        topSource: TokenUsageDashboardBarRow?,
        eventCount: Int
    ) -> String {
        guard eventCount > 0 else {
            return AppL10n.text(.openSetupPrompt, appLanguage: settings.appLanguage)
        }

        let task = topTask.map { "\($0.title) \($0.value)" }
            ?? AppL10n.text(.noTaskSplit, appLanguage: settings.appLanguage)
        let source = topSource.map { "\($0.title) \($0.value)" }
            ?? AppL10n.text(.noSourceSplit, appLanguage: settings.appLanguage)
        return AppL10n.eventsSummary(eventCount: eventCount, task: task, source: source, appLanguage: settings.appLanguage)
    }

    private func statusIconBadge(symbolName: String, tint: Color) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(tint.opacity(0.14))

            Image(systemName: symbolName)
                .font(.system(size: 15, weight: .bold))
                .symbolRenderingMode(.hierarchical)
        }
        .frame(width: 26, height: 26)
    }

    private func toolColor(for toolID: String) -> Color {
        TokenUsageAITool(rawValue: toolID.lowercased())?.dashboardTint ?? .secondary
    }
}
