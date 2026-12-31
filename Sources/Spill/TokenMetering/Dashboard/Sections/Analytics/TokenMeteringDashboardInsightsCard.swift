import SwiftUI

/// The breakdown, all open at once: models, work types, and work steps as
/// ranked lists, then raw input accounting beside work label coverage.
struct TokenMeteringDashboardInsightsCard: View {
    @ObservedObject var store: TokenUsageDashboardStore
    let language: TokenMeteringLanguage
    let showsPlaceholder: Bool
    /// Three lists side by side when the workspace has room; otherwise the
    /// two work lists share a row and models take their own.
    let isWide: Bool

    static let spacing: CGFloat = 10
    static let coverageWidth: CGFloat = 200

    var body: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            if isWide {
                row {
                    modelsCard
                    tasksCard
                    stagesCard
                }
            } else {
                row {
                    tasksCard
                    stagesCard
                }
                modelsCard.fixedSize(horizontal: false, vertical: true)
            }
            row {
                accountingCard
                coverageCard.frame(width: Self.coverageWidth)
            }
        }
    }

    /// Cards in one row share the height of the longest one.
    private func row<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: Self.spacing, content: content)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var modelsCard: some View {
        listCard(
            title: .breakdownModels,
            help: .modelBreakdown,
            info: (.modelInfoTitle, .modelInfoDetail),
            rows: store.snapshot.modelRows,
            empty: .noModelData,
            idPrefix: "model"
        )
    }

    private var tasksCard: some View {
        listCard(
            title: .breakdownTasks,
            help: .workflowBreakdownSubtitle,
            info: (.workflowInfoTitle, .workflowInfoDetail),
            rows: store.snapshot.taskRows,
            empty: .noWorkflowData,
            idPrefix: "task_chart"
        )
    }

    private var stagesCard: some View {
        listCard(
            title: .breakdownStages,
            help: .stageBreakdownSubtitle,
            info: (.stageInfoTitle, .stageInfoDetail),
            rows: store.snapshot.stageRows,
            empty: .noStageData,
            idPrefix: "stage_chart"
        )
    }

    private func listCard(
        title: TokenMeteringTextKey,
        help: TokenMeteringTextKey,
        info: (title: TokenMeteringTextKey, detail: TokenMeteringTextKey),
        rows: [TokenUsageDashboardBarRow],
        empty: TokenMeteringTextKey,
        idPrefix: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            header(title, help: help, info: info)
            if showsPlaceholder {
                TokenMeteringDashboardCompactLoadingRows()
            } else {
                TokenMeteringDashboardDistributionRows(
                    rows: rows,
                    emptyTitle: t(empty),
                    idPrefix: idPrefix,
                    language: language,
                    marker: store.liveUpdateMarker,
                    isLiveUpdated: { store.isLiveUpdated($0) }
                )
            }
        }
        .modifier(TokenMeteringDashboardCardSurface())
    }

    private var accountingCard: some View {
        let rows = store.snapshot.inputAccounting.rows.filter { $0.ratio > 0 }
        let columnCount = max(1, min(rows.count, isWide ? 4 : 2))

        return VStack(alignment: .leading, spacing: 8) {
            header(
                .breakdownAccounting,
                help: .inputAccountingSubtitle,
                info: (.inputAccountingInfoTitle, .inputAccountingInfoDetail)
            )
            if showsPlaceholder {
                TokenMeteringDashboardCompactLoadingRows()
            } else if rows.isEmpty {
                emptyLine(.noInputAccountingData)
            } else {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .topLeading), count: columnCount),
                    alignment: .leading,
                    spacing: 8
                ) {
                    ForEach(rows) { accountingEntry($0) }
                }
            }
        }
        .modifier(TokenMeteringDashboardCardSurface())
    }

    private func accountingEntry(_ row: TokenUsageDashboardBarRow) -> some View {
        let isLiveUpdated = store.isLiveUpdated("input_accounting:\(row.id)")

        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                TokenMeteringLiveUpdateDot(isActive: isLiveUpdated, marker: store.liveUpdateMarker)
                Text(row.title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Text(row.value)
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .lineLimit(1)
                .contentTransition(.numericText())
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.055))
                    Capsule()
                        .fill(Color.primary.opacity(0.32))
                        .frame(width: max(4, geometry.size.width * CGFloat(max(0, min(1, row.ratio)))))
                }
            }
            .frame(height: 4)
        }
        .help("\(row.title) \(row.value)")
        .accessibilityElement(children: .combine)
    }

    private var coverageCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            header(
                .workflowUsage,
                help: .workflowUsage,
                info: (.workflowUsageInfoTitle, .workflowUsageInfoDetail)
            )
            if showsPlaceholder {
                TokenMeteringDashboardCompactLoadingRows()
            } else if store.snapshot.workflowUsage.rows.isEmpty {
                emptyLine(.noWorkflowUsageData)
            } else {
                ForEach(store.snapshot.workflowUsage.rows) { row in
                    HStack(spacing: 4) {
                        TokenMeteringLiveUpdateDot(
                            isActive: store.isLiveUpdated("workflow_usage:\(row.id)"),
                            marker: store.liveUpdateMarker
                        )
                        Text(row.title)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        Text(row.value)
                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    }
                    .lineLimit(1)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .modifier(TokenMeteringDashboardCardSurface())
    }

    private func header(
        _ title: TokenMeteringTextKey,
        help: TokenMeteringTextKey,
        info: (title: TokenMeteringTextKey, detail: TokenMeteringTextKey)
    ) -> some View {
        HStack(spacing: 4) {
            Text(t(title))
                .font(.system(size: 12.5, weight: .bold))
                .lineLimit(1)
                .help(t(help))
                .accessibilityAddTraits(.isHeader)
            TokenMeteringInfoButton(title: t(info.title), detail: t(info.detail))
            Spacer(minLength: 0)
        }
    }

    private func emptyLine(_ key: TokenMeteringTextKey) -> some View {
        Text(t(key))
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func t(_ key: TokenMeteringTextKey) -> String {
        TokenMeteringL10n.text(key, language: language)
    }
}
