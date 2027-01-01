import Foundation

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
}
