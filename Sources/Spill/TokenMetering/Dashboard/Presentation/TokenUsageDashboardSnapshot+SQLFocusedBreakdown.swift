import Foundation

extension TokenUsageDashboardSnapshot {
    static func focusedBreakdown(
        _ aggregate: DashboardGroupedAggregate,
        totalTokens: Int,
        exactFreshTotalTokens: Int,
        inputScope: TokenUsageInputScope,
        language: TokenMeteringLanguage,
        visibleTools: Set<TokenUsageAITool>?
    ) -> TokenUsageDashboardFocusedSections.Breakdown {
        // Mirrors the original init's capturedUsageTokens: raw totalTokens for .includeCache,
        // the exact fresh (output + uncached input) sum for .freshOnly. Used as the denominator
        // for tool/model/task/stage rows -- unlike the totalTokens KPI, which always stays raw.
        let usageTokensTotal = inputScope == .includeCache ? totalTokens : exactFreshTotalTokens

        // Unlike toolFilters' totals (deliberately unfiltered by selectedTool), toolRows must
        // reflect the fully-focused scope -- selectedTool narrowing included -- matching the
        // original init's visibleCapturedToolTokens, which is built from focusedEvents.
        let toolRowTotals = aggregate.toolTotals().mapValues { $0.total(for: inputScope) }
        let toolRows = TokenUsageDashboardRowBuilder.rows(
            tokenValues: toolRowTotals.filter { tool, _ in visibleTools?.contains(tool) ?? true },
            totalTokens: usageTokensTotal,
            id: { $0.rawValue },
            label: { $0.compactDashboardLabel(language: language) }
        )

        let modelTotalsSQL = aggregate.modelTotals().mapValues { $0.total(for: inputScope) }
        let modelRows = TokenUsageDashboardRowBuilder.rows(
            tokenValues: modelTotalsSQL,
            totalTokens: usageTokensTotal,
            id: { $0 },
            label: { modelLabel($0, language: language) }
        )

        let taskTotalsSQL = aggregate.totalsByTool(key: \.taskType)
        let taskToolTotals = toolSplitTotals(taskTotalsSQL, inputScope: inputScope) {
            TokenUsageTaskType(rawValue: $0) ?? .uncategorized
        }
        let taskRows = TokenUsageDashboardRowBuilder.rows(
            tokenValues: taskToolTotals.mapValues { $0.values.reduce(0, +) },
            totalTokens: usageTokensTotal,
            id: { $0.rawValue },
            label: { $0.dashboardLabel(language: language) },
            toolTokens: { taskToolTotals[$0, default: [:]] }
        )

        let stageTotalsSQL = aggregate.totalsByTool(key: \.stage)
        let stageToolTotals = toolSplitTotals(stageTotalsSQL, inputScope: inputScope) {
            TokenUsageStage(rawValue: $0) ?? .summarize
        }
        let stageRows = TokenUsageDashboardRowBuilder.rows(
            tokenValues: stageToolTotals.mapValues { $0.values.reduce(0, +) },
            totalTokens: usageTokensTotal,
            id: { $0.rawValue },
            label: { $0.dashboardLabel(language: language) },
            toolTokens: { stageToolTotals[$0, default: [:]] }
        )

        let sourceTotalsSQL = aggregate.sourceTotals()
        var sourceTotals = [TokenUsageSource: Int]()
        for (key, value) in sourceTotalsSQL {
            guard let source = TokenUsageSource(rawValue: key) else { continue }
            sourceTotals[source] = value
        }
        let sourceRows = TokenUsageDashboardRowBuilder.rows(
            tokenValues: sourceTotals,
            totalTokens: totalTokens,
            id: { $0.rawValue },
            label: { $0.label(language: language) }
        )

        return TokenUsageDashboardFocusedSections.Breakdown(
            toolRows: toolRows,
            modelRows: modelRows,
            taskRows: taskRows,
            stageRows: stageRows,
            sourceRows: sourceRows
        )
    }

    /// Folds SQL (label, ai_tool) totals into [key: [tool: tokens]] for the selected scope. Several
    /// raw labels can collapse into one key (unrecognized labels fall back), so values accumulate.
    private static func toolSplitTotals<Key: Hashable>(
        _ totals: [String: [TokenUsageAITool: TokenUsageInputScopeTotals]],
        inputScope: TokenUsageInputScope,
        key: (String) -> Key
    ) -> [Key: [TokenUsageAITool: Int]] {
        var result = [Key: [TokenUsageAITool: Int]]()
        for (label, toolTotals) in totals {
            let mappedKey = key(label)
            for (tool, value) in toolTotals {
                result[mappedKey, default: [:]][tool, default: 0] += value.total(for: inputScope)
            }
        }
        return result
    }
}
