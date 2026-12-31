import SwiftUI

/// One switchable surface for models, work types, work steps, and raw input
/// accounting, with work label coverage underneath.
struct TokenMeteringDashboardInsightsCard: View {
    @ObservedObject var store: TokenUsageDashboardStore
    let language: TokenMeteringLanguage
    let accent: Color
    let showsPlaceholder: Bool
    @Binding var activeTab: TokenMeteringDashboardInsightsTab

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    title
                    Spacer(minLength: 6)
                    tabPicker
                }
                VStack(alignment: .leading, spacing: 8) {
                    title
                    tabPicker
                }
            }

            if showsPlaceholder {
                TokenMeteringDashboardCompactLoadingRows()
            } else {
                activeRows
                    .id(activeTab)
            }

            Spacer(minLength: 0)

            if !showsPlaceholder {
                Divider().background(Color.primary.opacity(0.05))
                coverageFooter
            }
        }
        .modifier(TokenMeteringDashboardCardSurface())
    }

    private var title: some View {
        HStack(spacing: 4) {
            Text(t(.breakdownTitle))
                .font(.system(size: 13, weight: .bold))
                .lineLimit(1)
                .fixedSize()
                .accessibilityAddTraits(.isHeader)
            TokenMeteringInfoButton(title: t(infoKeys.title), detail: t(infoKeys.detail))
        }
    }

    private var tabPicker: some View {
        HStack(spacing: 2) {
            ForEach(TokenMeteringDashboardInsightsTab.allCases) { tab in
                let isSelected = activeTab == tab
                Button {
                    activeTab = tab
                } label: {
                    Text(t(tabKey(tab)))
                        .font(.system(size: 10, weight: isSelected ? .bold : .medium))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 7)
                        .frame(height: 24)
                        .background(
                            Color.primary.opacity(isSelected ? 0.10 : 0),
                            in: RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.badge, style: .continuous)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(t(tabHelpKey(tab)))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(
            Color.primary.opacity(0.035),
            in: RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.control, style: .continuous)
        )
    }

    private var activeRows: some View {
        let content = rowsContent
        return TokenMeteringDashboardDistributionRows(
            rows: content.rows,
            emptyTitle: t(content.empty),
            idPrefix: content.idPrefix,
            language: language,
            marker: store.liveUpdateMarker,
            isLiveUpdated: { store.isLiveUpdated($0) }
        )
    }

    private var rowsContent: (rows: [TokenUsageDashboardBarRow], empty: TokenMeteringTextKey, idPrefix: String) {
        switch activeTab {
        case .models:
            return (store.snapshot.modelRows, .noModelData, "model")
        case .tasks:
            return (store.snapshot.taskRows, .noWorkflowData, "task_chart")
        case .stages:
            return (store.snapshot.stageRows, .noStageData, "stage_chart")
        case .accounting:
            return (store.snapshot.inputAccounting.rows, .noInputAccountingData, "input_accounting")
        }
    }

    private var coverageFooter: some View {
        HStack(spacing: 12) {
            if store.snapshot.workflowUsage.rows.isEmpty {
                Text(t(.noWorkflowUsageData))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            ForEach(store.snapshot.workflowUsage.rows) { row in
                HStack(spacing: 4) {
                    TokenMeteringLiveUpdateDot(
                        isActive: store.isLiveUpdated("workflow_usage:\(row.id)"),
                        marker: store.liveUpdateMarker
                    )
                    Text(row.title)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(row.value)
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                }
                .lineLimit(1)
                .accessibilityElement(children: .combine)
            }
            Spacer(minLength: 0)
            TokenMeteringInfoButton(title: t(.workflowUsageInfoTitle), detail: t(.workflowUsageInfoDetail))
        }
    }

    private var infoKeys: (title: TokenMeteringTextKey, detail: TokenMeteringTextKey) {
        switch activeTab {
        case .models: return (.modelInfoTitle, .modelInfoDetail)
        case .tasks: return (.workflowInfoTitle, .workflowInfoDetail)
        case .stages: return (.stageInfoTitle, .stageInfoDetail)
        case .accounting: return (.inputAccountingInfoTitle, .inputAccountingInfoDetail)
        }
    }

    private func tabKey(_ tab: TokenMeteringDashboardInsightsTab) -> TokenMeteringTextKey {
        switch tab {
        case .models: return .breakdownTabModels
        case .tasks: return .breakdownTabTasks
        case .stages: return .breakdownTabStages
        case .accounting: return .breakdownTabAccounting
        }
    }

    private func tabHelpKey(_ tab: TokenMeteringDashboardInsightsTab) -> TokenMeteringTextKey {
        switch tab {
        case .models: return .modelBreakdown
        case .tasks: return .workflowBreakdownSubtitle
        case .stages: return .stageBreakdownSubtitle
        case .accounting: return .inputAccountingSubtitle
        }
    }

    private func t(_ key: TokenMeteringTextKey) -> String {
        TokenMeteringL10n.text(key, language: language)
    }
}
