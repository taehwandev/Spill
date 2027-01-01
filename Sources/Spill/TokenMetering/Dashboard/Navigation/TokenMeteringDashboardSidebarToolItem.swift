import SwiftUI

/// One AI tool in the sidebar: usage, share of the total, running state, a
/// service badge only when the provider reports a problem, and its limits.
/// Selecting the tool and opening limit detail are two sibling buttons inside
/// one card, never nested, so each keeps its own hit area and focus.
struct TokenMeteringDashboardSidebarToolItem: View {
    let filter: TokenUsageDashboardToolFilter
    @ObservedObject var store: TokenUsageDashboardStore
    @ObservedObject var cloudServiceStatusStore: CloudServiceStatusStore
    @ObservedObject var aiStatusStore: AIStatusStore
    let appLanguage: SpillAppLanguage
    let limitsPresentation: TokenMeteringDashboardLimitsPresentation
    @State private var isHovered = false

    var body: some View {
        let liveUpdateID = "filter:tool:\(filter.id)"
        let isLiveUpdated = store.isLiveUpdated(liveUpdateID)
        let isSelected = store.selectedTool == filter.tool
        let serviceStatus = filter.tool.flatMap(serviceStatus)
        let issueStatus = serviceStatus?.health.isServerIssue == true ? serviceStatus : nil
        let tint = issueStatus?.health.serverStatusTint ?? filter.tool?.dashboardTint ?? SpillSurfaceStyle.brandTint

        return VStack(alignment: .leading, spacing: 6) {
            Button {
                // Clicking the selected tool again returns to every tool.
                store.setSelectedTool(isSelected ? nil : filter.tool)
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    titleRow(issueStatus: issueStatus, isLiveUpdated: isLiveUpdated, isSelected: isSelected, tint: tint)
                    shareBar(tint: tint, isSelected: isSelected)
                    captionRow
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(lastUpdatedHelp)
            .accessibilityValue(Text(runningAccessibilityValue))
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            TokenMeteringDashboardSidebarLimits(
                group: filter.tool.flatMap(limitsPresentation.group(for:)),
                presentation: limitsPresentation,
                tint: tint
            )
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.control, style: .continuous)
                .fill(backgroundFill(isSelected: isSelected, hasIssue: issueStatus != nil, tint: tint))
        )
        .overlay {
            RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.control, style: .continuous)
                .stroke(
                    isSelected || issueStatus != nil
                        ? tint.opacity(0.30)
                        : SpillSurfaceStyle.Border.controlStroke(isHovered: isHovered),
                    lineWidth: SpillSurfaceStyle.Border.hairlineWidth
                )
        }
        .animation(SpillSurfaceStyle.Hover.animation, value: isHovered)
        .onHover { isHovered = $0 }
        .modifier(TokenMeteringLiveUpdateEffect(
            isActive: isLiveUpdated && !isSelected,
            marker: store.liveUpdateMarker,
            cornerRadius: SpillSurfaceStyle.Radius.control
        ))
    }

    private func backgroundFill(isSelected: Bool, hasIssue: Bool, tint: Color) -> Color {
        if isSelected {
            return tint.opacity(0.12)
        }
        if hasIssue {
            return tint.opacity(0.07)
        }
        return isHovered ? SpillSurfaceStyle.Surface.interactiveControlFill(isHovered: true) : .clear
    }

    /// When the name, badge, and value do not fit side by side, the name takes
    /// the whole first line so a large total never truncates it.
    private func titleRow(
        issueStatus: CloudServiceStatusItem?,
        isLiveUpdated: Bool,
        isSelected: Bool,
        tint: Color
    ) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                toolName(isSelected: isSelected, tint: tint)
                    .fixedSize()
                if let issueStatus {
                    badge(issueStatus)
                }
                Spacer(minLength: 4)
                usage(isLiveUpdated: isLiveUpdated, isSelected: isSelected, tint: tint)
            }
            VStack(alignment: .leading, spacing: 4) {
                toolName(isSelected: isSelected, tint: tint)
                HStack(spacing: 6) {
                    if let issueStatus {
                        badge(issueStatus)
                    }
                    Spacer(minLength: 4)
                    usage(isLiveUpdated: isLiveUpdated, isSelected: isSelected, tint: tint)
                }
            }
        }
    }

    private func badge(_ item: CloudServiceStatusItem) -> some View {
        CloudServiceStatusBadge(item: item, appLanguage: appLanguage)
            .fixedSize(horizontal: true, vertical: false)
    }

    private func toolName(isSelected: Bool, tint: Color) -> some View {
        HStack(spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                Circle().fill(tint).frame(width: 8, height: 8)
                if isToolRunning {
                    Circle().fill(Color.green).frame(width: 5, height: 5).offset(x: 2, y: 2)
                }
            }
            .frame(width: 12, height: 12)

            Text(filter.title)
                .font(.system(size: 11.5, weight: isSelected ? .bold : .semibold))
                .foregroundStyle(isSelected ? tint : .primary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    private func usage(isLiveUpdated: Bool, isSelected: Bool, tint: Color) -> some View {
        HStack(spacing: 4) {
            Text(filter.detail)
                .redacted(reason: store.isAwaitingSelection ? .placeholder : [])
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(isSelected ? tint : .primary)
                .lineLimit(1)
                .fixedSize()
                .contentTransition(.numericText())
            TokenMeteringLiveUpdateDot(isActive: isLiveUpdated, marker: store.liveUpdateMarker, tint: tint)
        }
    }

    private func shareBar(tint: Color, isSelected: Bool) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.065))
                if filter.shareRatio > 0, !store.isAwaitingSelection {
                    Capsule()
                        .fill(tint.opacity(isSelected ? 0.90 : 0.72))
                        .frame(width: max(3, geometry.size.width * CGFloat(min(1, filter.shareRatio))))
                }
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }

    /// The share is worded "of total" so it can never be read as one of the
    /// remaining-limit percents below it.
    private var captionRow: some View {
        HStack(spacing: 6) {
            if let shareLabel = filter.shareLabel {
                Text(TokenMeteringL10n.toolShareOfTotal(shareLabel, language: language))
                    .redacted(reason: store.isAwaitingSelection ? .placeholder : [])
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 4)
            if let status = runningCaption {
                Text(status)
                    .foregroundStyle(isToolRunning ? Color.primary.opacity(0.8) : Color.secondary)
            }
        }
        .font(.system(size: 10, weight: .medium))
        .monospacedDigit()
        .lineLimit(1)
    }
}

private extension TokenMeteringDashboardSidebarToolItem {
    var language: TokenMeteringLanguage { limitsPresentation.language }

    var localStatus: LocalAIToolStatus? {
        guard let kind = filter.tool?.localAIToolKind else { return nil }
        return aiStatusStore.statuses.first(where: { $0.kind == kind })
    }

    var isToolRunning: Bool {
        localStatus?.hasRunningProcesses ?? false
    }

    var runningCaption: String? {
        guard let localStatus, localStatus.hasRunningProcesses else { return nil }
        return TokenMeteringL10n.runningProcesses(
            count: localStatus.processSummary.processCount,
            language: language
        )
    }

    /// The visual running cue is a dot and a caption; VoiceOver gets the state
    /// as text, including the idle one.
    var runningAccessibilityValue: String {
        guard let localStatus else { return "" }
        if let runningCaption {
            return runningCaption
        }
        return localStatus.value.isEmpty ? AppL10n.text(.idle, appLanguage: appLanguage) : localStatus.value
    }

    var lastUpdatedHelp: String {
        guard let lastUpdated else {
            return filter.title
        }
        return "\(filter.title) · \(lastUpdated)"
    }

    var lastUpdated: String? {
        switch filter.tool {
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

    func serviceStatus(for tool: TokenUsageAITool) -> CloudServiceStatusItem? {
        CloudServiceStatusPresentation.serviceStatus(
            for: tool,
            in: cloudServiceStatusStore.snapshot
        )
    }
}
