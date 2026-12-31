import SwiftUI

/// One AI tool filter tab. The tab answers "how much did this tool use and
/// how much is left": usage on top, the tool's limit readings underneath.
/// Running state stays a small sparkle on the droplet, and the cloud service
/// badge appears only when the provider reports a problem. Process counts and
/// healthy service states live in the Agent Connection Status rail.
///
/// Selecting the tool and opening limit detail are two sibling buttons inside
/// one card, never nested, so each keeps its own hit area and focus.
struct TokenMeteringDashboardToolTab: View {
    let filter: TokenUsageDashboardToolFilter
    @ObservedObject var store: TokenUsageDashboardStore
    @ObservedObject var cloudServiceStatusStore: CloudServiceStatusStore
    @ObservedObject var aiStatusStore: AIStatusStore
    let appLanguage: SpillAppLanguage
    let selectedControlAccent: Color
    let selectedControlAccentHighlight: Color
    let limitsPresentation: TokenMeteringDashboardLimitsPresentation
    @State private var isHovered = false
}

extension TokenMeteringDashboardToolTab {
    var body: some View {
        let liveUpdateID = "filter:tool:\(filter.id)"
        let isLiveUpdated = store.isLiveUpdated(liveUpdateID)
        let isSelected = store.selectedTool == filter.tool
        let serviceStatus = filter.tool.flatMap(serviceStatus)
        let hasServerIssue = serviceStatus?.health.isServerIssue ?? false
        let statusTint = serviceStatus?.health.serverStatusTint ?? Color.teal
        let toolTint = filter.tool?.dashboardTint ?? selectedControlAccent
        let tabAccent = hasServerIssue ? statusTint : toolTint
        let limitGroup = filter.tool.flatMap(limitsPresentation.group(for:))

        return VStack(alignment: .leading, spacing: 8) {
            Button {
                // Clicking the selected card again returns to every tool, so
                // the All control is never the only way back.
                store.setSelectedTool(isSelected ? nil : filter.tool)
            } label: {
                HStack(spacing: 8) {
                    leadingStatusIndicator(tabAccent: tabAccent)

                    tabLabel(
                        issueStatus: hasServerIssue ? serviceStatus : nil,
                        isActive: isLiveUpdated,
                        isSelected: isSelected,
                        tint: tabAccent
                    )
                }
                .foregroundStyle(isSelected ? tabAccent : .primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(lastUpdatedHelp)
            .accessibilityValue(Text(runningAccessibilityValue))

            TokenMeteringDashboardToolTabLimits(group: limitGroup, presentation: limitsPresentation)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(tabBackground(isSelected: isSelected, hasServerIssue: hasServerIssue, tabAccent: tabAccent))
        .clipShape(RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.tile, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.tile, style: .continuous)
                .stroke(
                    isSelected ? tabAccent.opacity(0.28) : (hasServerIssue ? tabAccent.opacity(0.30) : SpillSurfaceStyle.Border.controlStroke(isHovered: isHovered)),
                    lineWidth: isSelected ? 0.8 : SpillSurfaceStyle.Border.hairlineWidth
                )
        }
        .animation(SpillSurfaceStyle.Hover.animation, value: isHovered)
        .onHover { hovering in
            isHovered = hovering
        }
        .modifier(TokenMeteringLiveUpdateEffect(isActive: isLiveUpdated && !isSelected, marker: store.liveUpdateMarker, cornerRadius: SpillSurfaceStyle.Radius.tile))
    }

    private func tabBackground(isSelected: Bool, hasServerIssue: Bool, tabAccent: Color) -> some View {
        RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.tile, style: .continuous)
            .fill(
                isSelected
                    ? tabAccent.opacity(0.14)
                    : (hasServerIssue ? tabAccent.opacity(0.10) : SpillSurfaceStyle.Surface.interactiveControlFill(isHovered: isHovered))
            )
    }
}

extension TokenMeteringDashboardToolTab {
    @ViewBuilder
    private func leadingStatusIndicator(tabAccent: Color) -> some View {
        let dropHeight: CGFloat = 13
        let dropWidth: CGFloat = dropHeight * WaterDropletOutline.aspectRatio

        ZStack(alignment: .bottomTrailing) {
            WaterDropletShape()
                .fill(
                    LinearGradient(
                        colors: [
                            tabAccent.opacity(0.85),
                            tabAccent
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: dropWidth, height: dropHeight)

            if filter.tool != nil {
                // AI tool tab: the sparkle turns green while the tool runs.
                Image(systemName: "sparkle")
                    .font(.system(size: 6.5, weight: .bold))
                    .foregroundStyle(
                        isToolRunning
                            ? Color.green
                            : Color(red: 0.35, green: 0.85, blue: 0.95)
                    )
                    .shadow(color: Color.black.opacity(0.25), radius: 1, x: 0, y: 0.5)
                    .offset(x: 3.5, y: 2.5)
            }
        }
        .frame(width: 16, height: 16)
    }

    /// One row: name (and any service issue) on the left, usage on the right.
    /// The share is worded "58% of total" in plain secondary text so it can
    /// never be read as one of the remaining-limit percents below it.
    private func tabLabel(
        issueStatus: CloudServiceStatusItem?,
        isActive: Bool,
        isSelected: Bool,
        tint: Color
    ) -> some View {
        HStack(spacing: 5) {
            Text(filter.title)
                .font(.system(size: 11.5, weight: isSelected ? .bold : .semibold))
                .lineLimit(1)
                .layoutPriority(2)
                .minimumScaleFactor(0.78)

            if let issueStatus {
                CloudServiceStatusBadge(item: issueStatus, appLanguage: appLanguage)
                    .fixedSize(horizontal: true, vertical: false)
            }

            Spacer(minLength: 6)

            Text(usageSummary)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(isSelected ? tint.opacity(0.85) : .secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .layoutPriority(1)

            TokenMeteringLiveUpdateDot(
                isActive: isActive,
                marker: store.liveUpdateMarker,
                tint: tint
            )
        }
    }

    /// "78.15M · 58.4% of total"; the share drops out only when it is unknown.
    private var usageSummary: String {
        guard let shareLabel = filter.shareLabel else { return filter.detail }
        let share = TokenMeteringL10n.toolShareOfTotal(shareLabel, language: limitsPresentation.language)
        return "\(filter.detail) · \(share)"
    }
}

extension TokenMeteringDashboardToolTab {
    private var lastUpdatedHelp: String {
        guard let lastUpdated = lastUpdatedString(for: filter.tool) else {
            return filter.title
        }
        return "\(filter.title) · \(lastUpdated)"
    }

    private func lastUpdatedString(for tool: TokenUsageAITool?) -> String? {
        guard let tool else { return nil }
        switch tool {
        case .codex:
            return store.snapshot.codexLastUpdatedString
        case .claude:
            return store.snapshot.claudeLastUpdatedString
        case .antigravity:
            return store.snapshot.antigravityLastUpdatedString
        case .grok:
            return store.snapshot.grokLastUpdatedString
        default:
            return nil
        }
    }

    private func serviceStatus(for tool: TokenUsageAITool) -> CloudServiceStatusItem? {
        CloudServiceStatusPresentation.serviceStatus(
            for: tool,
            in: cloudServiceStatusStore.snapshot
        )
    }

    private var localStatus: LocalAIToolStatus? {
        guard let kind = filter.tool?.localAIToolKind else { return nil }
        return aiStatusStore.statuses.first(where: { $0.kind == kind })
    }

    private var isToolRunning: Bool {
        localStatus?.hasRunningProcesses ?? false
    }

    /// The visual running cue is a color change only, so VoiceOver gets the
    /// same state as text.
    private var runningAccessibilityValue: String {
        guard let localStatus else { return "" }
        if localStatus.hasRunningProcesses {
            return localStatus.value
        }
        return localStatus.value.isEmpty ? AppL10n.text(.idle, appLanguage: appLanguage) : localStatus.value
    }
}
