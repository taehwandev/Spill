import Foundation

extension TokenUsageDashboardSnapshot {
    /// `base` narrowed to one of its Work Items. Everything that does not follow the Work Item
    /// (the list itself, folder and tool choices, period chips, calendar) is taken from `base`,
    /// so selecting and clearing a Work Item does not aggregate the whole range again.
    static func focusingSQLWorkItem(
        _ sessionID: String,
        in base: TokenUsageDashboardSnapshot,
        usageStore: TokenUsageStore,
        selectedTool: TokenUsageAITool?,
        selectedPeriod: TokenUsageDashboardPeriod,
        selectedCalendarDayID: String?,
        periodOffset: Int,
        inputScope: TokenUsageInputScope,
        language: TokenMeteringLanguage,
        showAdvancedTools: Bool,
        visibleTools: Set<TokenUsageAITool>?,
        now: Date,
        calendar: Calendar,
        locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent,
        database: OpaquePointer? = nil
    ) -> TokenUsageDashboardSnapshot? {
        guard let row = base.sessions.first(where: { $0.id == sessionID }) else { return base }
        let dashboardToolsOnly = !showAdvancedTools
        let effectiveVisibleTools = selectedTool.flatMap { tool in
            tool.isDashboardTool && (visibleTools?.contains(tool) ?? true) ? Set([tool]) : nil
        } ?? visibleTools
        let selectedDay = selectedCalendarDayID.flatMap { date(forDayID: $0, calendar: calendar) }
        let requestRange: DateRange
        if let selectedDay {
            let start = calendar.startOfDay(for: selectedDay)
            requestRange = DateRange(start: start, end: calendar.date(byAdding: .day, value: 1, to: start))
        } else {
            requestRange = cutoffDateRange(for: selectedPeriod, periodOffset: periodOffset, now: now, calendar: calendar)
        }

        let failureObserver = TokenUsageQueryFailureObserver()
        return usageStore.withDatabaseConnection(database, default: nil) { database in
            guard let key = workItemKey(
                for: row, usageStore: usageStore, range: requestRange,
                dashboardToolsOnly: dashboardToolsOnly, visibleTools: effectiveVisibleTools,
                calendar: calendar, database: database, failureObserver: failureObserver
            ), let day = date(forDayID: key.dayBucket, calendar: calendar) else {
                return failureObserver.didFail ? nil : base
            }

            let dayStart = calendar.startOfDay(for: day)
            let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
            let range = DateRange(
                start: max(requestRange.start ?? dayStart, dayStart),
                end: min(requestRange.end ?? dayEnd, dayEnd)
            )
            let drilldown = TokenUsageDashboardDrilldown(
                projectID: key.projectID, taskType: key.taskType.rawValue, stage: key.stage.rawValue
            )
            let aggregate = usageStore.loadDashboardGroupedAggregate(
                startingAt: range.start,
                endingBefore: range.end,
                dashboardToolsOnly: dashboardToolsOnly,
                visibleTools: effectiveVisibleTools,
                database: database,
                failureObserver: failureObserver
            ).narrowed(to: drilldown)
            let sections = focusedSections(
                aggregate: aggregate,
                drilldown: drilldown,
                range: range,
                usageStore: usageStore,
                selectedPeriod: selectedPeriod,
                periodOffset: periodOffset,
                inputScope: inputScope,
                language: language,
                dashboardToolsOnly: dashboardToolsOnly,
                visibleTools: visibleTools,
                effectiveVisibleTools: effectiveVisibleTools,
                now: now,
                calendar: calendar,
                locale: locale,
                timeZone: timeZone,
                database: database,
                failureObserver: failureObserver
            )

            var snapshot = base.replacingFocusedSections(sections)
            snapshot.selectedSession = row
            // A navigated Work Item view reports only what its own window holds.
            if selectedDay == nil, periodOffset != 0, base.selectedProjectID == nil {
                snapshot.replaceLastUpdated(
                    usageStore.lastUpdatedByTool(
                        startingAt: requestRange.start,
                        endingBefore: requestRange.end,
                        dashboardToolsOnly: dashboardToolsOnly,
                        visibleTools: visibleTools,
                        database: database,
                        failureObserver: failureObserver
                    ),
                    now: now, calendar: calendar, locale: locale, timeZone: timeZone
                )
            }
            return failureObserver.didFail ? nil : snapshot
        }
    }
}

private extension TokenUsageDashboardSnapshot {
    /// A Work Item is one folder, task and stage on one local day. Its row names the
    /// folder; the rest of the key comes from reading that folder's rows again.
    static func workItemKey(
        for row: TokenUsageDashboardSessionRow,
        usageStore: TokenUsageStore,
        range: DateRange,
        dashboardToolsOnly: Bool,
        visibleTools: Set<TokenUsageAITool>?,
        calendar: Calendar,
        database: OpaquePointer,
        failureObserver: TokenUsageQueryFailureObserver
    ) -> TokenUsageDashboardWorkItemKey? {
        var accumulator = TokenUsageDashboardSessionAccumulator()
        usageStore.forEachSessionSourceRow(
            startingAt: range.start,
            endingBefore: range.end,
            dashboardToolsOnly: dashboardToolsOnly,
            visibleTools: visibleTools,
            projectID: row.projectID,
            calendar: calendar,
            database: database,
            failureObserver: failureObserver
        ) { accumulator.add($0) }
        return accumulator.key(forID: row.id)
    }

    func replacingFocusedSections(_ sections: TokenUsageDashboardFocusedSections) -> TokenUsageDashboardSnapshot {
        var snapshot = self
        snapshot.eventCount = sections.eventCount
        snapshot.totalTokens = sections.totalTokens
        snapshot.kpis = sections.kpis
        snapshot.toolRows = sections.breakdown.toolRows
        snapshot.modelRows = sections.breakdown.modelRows
        snapshot.workflowUsage = sections.workflowUsage
        snapshot.inputAccounting = sections.inputAccounting
        snapshot.taskRows = sections.breakdown.taskRows
        snapshot.stageRows = sections.breakdown.stageRows
        snapshot.sourceRows = sections.breakdown.sourceRows
        snapshot.trendBuckets = sections.trendBuckets
        snapshot.comparisonTotalTokens = nil
        return snapshot
    }

    mutating func replaceLastUpdated(
        _ lastUpdated: [TokenUsageAITool: Date],
        now: Date,
        calendar: Calendar,
        locale: Locale,
        timeZone: TimeZone
    ) {
        func string(_ date: Date?) -> String? {
            date.map { Self.formatLocalTimestamp($0, now: now, calendar: calendar, locale: locale, timeZone: timeZone) }
        }
        codexLastUpdated = lastUpdated[.codex]
        claudeLastUpdated = lastUpdated[.claude]
        antigravityLastUpdated = lastUpdated[.antigravity]
        grokLastUpdated = lastUpdated[.grok]
        overallLastUpdated = lastUpdated.values.max()
        codexLastUpdatedString = string(codexLastUpdated)
        claudeLastUpdatedString = string(claudeLastUpdated)
        antigravityLastUpdatedString = string(antigravityLastUpdated)
        grokLastUpdatedString = string(grokLastUpdated)
        overallLastUpdatedString = string(overallLastUpdated)
    }
}
