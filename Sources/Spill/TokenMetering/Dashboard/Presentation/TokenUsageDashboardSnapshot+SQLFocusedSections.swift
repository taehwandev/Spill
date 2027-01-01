import Foundation

/// Everything that follows the focused records: one folder, one Work Item, or all of them.
struct TokenUsageDashboardFocusedSections {
    let eventCount: Int
    let totalTokens: Int
    let kpis: [TokenUsageDashboardKPI]
    let inputAccounting: TokenUsageDashboardInputAccounting
    let breakdown: TokenUsageDashboardFocusedBreakdown
    let workflowUsage: TokenUsageDashboardWorkflowUsage
    let trendBuckets: [TokenUsageDashboardTrendBucket]
}

struct TokenUsageDashboardFocusedBreakdown {
    let toolRows: [TokenUsageDashboardBarRow]
    let modelRows: [TokenUsageDashboardBarRow]
    let taskRows: [TokenUsageDashboardBarRow]
    let stageRows: [TokenUsageDashboardBarRow]
    let sourceRows: [TokenUsageDashboardBarRow]
}

extension TokenUsageDashboardSnapshot {
    static func focusedSections(
        aggregate: DashboardGroupedAggregate,
        drilldown: TokenUsageDashboardDrilldown,
        range: DateRange,
        usageStore: TokenUsageStore,
        selectedPeriod: TokenUsageDashboardPeriod,
        periodOffset: Int,
        inputScope: TokenUsageInputScope,
        language: TokenMeteringLanguage,
        dashboardToolsOnly: Bool,
        visibleTools: Set<TokenUsageAITool>?,
        effectiveVisibleTools: Set<TokenUsageAITool>?,
        now: Date,
        calendar: Calendar,
        locale: Locale,
        timeZone: TimeZone,
        database: OpaquePointer,
        failureObserver: TokenUsageQueryFailureObserver
    ) -> TokenUsageDashboardFocusedSections {
        let focused = aggregate.focusedTotals()
        // Bounded to the focused range, matching what focusedEvents (period-filtered) would contain
        // in the original: an unbounded fetch would let out-of-window rows (e.g. an old month
        // while viewing "7 days") leak into the per-bucket max() used for chart ratios, even
        // though those rows are never actually rendered as a bucket.
        let trendRows = usageStore.trendSourceRows(
            startingAt: range.start,
            endingBefore: range.end,
            dashboardToolsOnly: dashboardToolsOnly,
            visibleTools: effectiveVisibleTools,
            drilldown: drilldown,
            calendar: calendar,
            database: database,
            failureObserver: failureObserver
        )
        let trendBuckets = TokenUsageDashboardTrendBucketBuilder.buckets(
            sourceRows: trendRows,
            selectedPeriod: selectedPeriod,
            language: language,
            now: now,
            periodOffset: periodOffset,
            calendar: calendar,
            locale: locale,
            timeZone: timeZone,
            inputScope: inputScope,
            visibleTools: visibleTools
        )

        return TokenUsageDashboardFocusedSections(
            eventCount: focused.eventCount,
            totalTokens: focused.totalTokens,
            kpis: focusedKPIs(
                eventCount: focused.eventCount, totalTokens: focused.totalTokens,
                inputTokens: focused.inputTokens, outputTokens: focused.outputTokens, language: language
            ),
            inputAccounting: focusedInputAccounting(
                aggregate, inputTokens: focused.inputTokens, language: language
            ),
            breakdown: focusedBreakdown(
                aggregate, totalTokens: focused.totalTokens,
                exactFreshTotalTokens: focused.exactFreshTotalTokens,
                inputScope: inputScope, language: language, visibleTools: visibleTools
            ),
            workflowUsage: focusedWorkflowUsage(
                eventCount: focused.eventCount, totalTokens: focused.totalTokens,
                assistedEventCount: focused.assistedEventCount,
                assistedTotalTokens: focused.assistedTotalTokens, language: language
            ),
            trendBuckets: trendBuckets
        )
    }
}

private extension TokenUsageDashboardSnapshot {
    static func focusedKPIs(
        eventCount: Int, totalTokens: Int, inputTokens: Int, outputTokens: Int,
        language: TokenMeteringLanguage
    ) -> [TokenUsageDashboardKPI] {
        return [
            TokenUsageDashboardKPI(
                id: "total",
                title: TokenMeteringL10n.text(.totalTokens, language: language),
                value: formatTokens(totalTokens),
                detail: TokenMeteringL10n.localEventsDetail(eventCount: eventCount, language: language)
            ),
            TokenUsageDashboardKPI(
                id: "input",
                title: TokenMeteringL10n.text(.input, language: language),
                value: formatTokens(inputTokens),
                detail: percentageDetail(value: inputTokens, total: totalTokens, language: language)
            ),
            TokenUsageDashboardKPI(
                id: "output",
                title: TokenMeteringL10n.text(.output, language: language),
                value: formatTokens(outputTokens),
                detail: percentageDetail(value: outputTokens, total: totalTokens, language: language)
            )
        ]
    }

    static func focusedInputAccounting(
        _ aggregate: DashboardGroupedAggregate, inputTokens: Int, language: TokenMeteringLanguage
    ) -> TokenUsageDashboardInputAccounting {
        let inputAccountingSQL = aggregate.inputAccountingByTool()
        var accountingTotals = [TokenUsageInputAccountingCategory: Int]()
        var accountingToolTotals = [TokenUsageInputAccountingCategory: [TokenUsageAITool: Int]]()
        for (tool, categories) in inputAccountingSQL {
            for (key, value) in categories {
                guard let category = TokenUsageInputAccountingCategory(rawValue: key) else { continue }
                accountingTotals[category, default: 0] += value
                accountingToolTotals[category, default: [:]][tool, default: 0] += value
            }
        }
        let inputAccountingRows = TokenUsageDashboardRowBuilder.rows(
            candidates: TokenUsageInputAccountingCategory.allCases,
            totalTokens: inputTokens,
            tokens: { accountingTotals[$0, default: 0] },
            id: { $0.rawValue },
            label: { $0.label(language: language) },
            toolTokens: { accountingToolTotals[$0, default: [:]] }
        )
        return TokenUsageDashboardInputAccounting(
            rows: inputAccountingRows,
            rawInputTokens: inputTokens,
            exactFreshInputTokens: accountingTotals[.uncachedInput, default: 0]
        )
    }

    static func focusedBreakdown(
        _ aggregate: DashboardGroupedAggregate,
        totalTokens: Int,
        exactFreshTotalTokens: Int,
        inputScope: TokenUsageInputScope,
        language: TokenMeteringLanguage,
        visibleTools: Set<TokenUsageAITool>?
    ) -> TokenUsageDashboardFocusedBreakdown {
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

        return TokenUsageDashboardFocusedBreakdown(
            toolRows: toolRows,
            modelRows: modelRows,
            taskRows: taskRows,
            stageRows: stageRows,
            sourceRows: sourceRows
        )
    }

    static func focusedWorkflowUsage(
        eventCount: Int, totalTokens: Int, assistedEventCount: Int, assistedTotalTokens: Int,
        language: TokenMeteringLanguage
    ) -> TokenUsageDashboardWorkflowUsage {
        let workflowUsage: TokenUsageDashboardWorkflowUsage
        if eventCount == 0 {
            workflowUsage = TokenUsageDashboardWorkflowUsage(rows: [])
        } else {
            let workRatio = chartRatio(tokens: assistedEventCount, totalTokens: eventCount)
            let tokenRatio = chartRatio(tokens: assistedTotalTokens, totalTokens: totalTokens)
            workflowUsage = TokenUsageDashboardWorkflowUsage(rows: [
                TokenUsageDashboardBarRow(
                    id: "work",
                    title: TokenMeteringL10n.text(.workflowAssistedWork, language: language),
                    value: formatPercentage(workRatio * 100.0),
                    ratio: workRatio
                ),
                TokenUsageDashboardBarRow(
                    id: "tokens",
                    title: TokenMeteringL10n.text(.workflowAssistedTokens, language: language),
                    value: formatPercentage(tokenRatio * 100.0),
                    ratio: tokenRatio
                )
            ])
        }
        return workflowUsage
    }

    /// Folds SQL (label, ai_tool) totals into [key: [tool: tokens]] for the selected scope. Several
    /// raw labels can collapse into one key (unrecognized labels fall back), so values accumulate.
    static func toolSplitTotals<Key: Hashable>(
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
