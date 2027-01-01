import Foundation

/// Builds the full TokenUsageDashboardSnapshot from SQL aggregate queries instead of a raw
/// events array, including folder and Work Item selections, so no dashboard view has to load
/// and hold the stored events just to answer aggregate totals.
///
/// Every field here mirrors TokenMeteringPresentationModel's private init over the events the
/// dashboard would have loaded for the same request; the events-based path remains for the
/// onboarding preview and synchronous rebuilds.
///
/// A nil return always means "could not read right now" -- the shared connection failed to open,
/// or any one statement in the batch failed to prepare or step (see TokenUsageQueryFailureObserver).
/// It never means "no data": an empty store reads back a non-nil empty snapshot. Callers rely on
/// that distinction to keep showing the last known-good snapshot on a transient failure instead of
/// overwriting it with a blank one.
extension TokenUsageDashboardSnapshot {
    static func buildFromSQLAggregates(
        usageStore: TokenUsageStore,
        selectedTool: TokenUsageAITool? = nil,
        selectedPeriod: TokenUsageDashboardPeriod = .all,
        selectedCalendarDayID: String? = nil,
        selectedProjectID: String? = nil,
        selectedSessionID: String? = nil,
        inputScope: TokenUsageInputScope = .includeCache,
        language: TokenMeteringLanguage = .current(),
        localAliases: [String: String] = [:],
        showAdvancedTools: Bool = false,
        visibleTools: Set<TokenUsageAITool>? = nil,
        now: Date = Date(),
        calendarMonthStart: Date? = nil,
        periodOffset: Int = 0,
        calendar: Calendar = .autoupdatingCurrent,
        locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent,
        includesSessions: Bool = true,
        preloadedPeriodFilterTotals: [TokenUsageDashboardPeriod: TokenUsageInputScopeTotals]? = nil,
        database: OpaquePointer? = nil
    ) -> TokenUsageDashboardSnapshot? {
        let dashboardToolsOnly = !showAdvancedTools
        let selectedDashboardTool = selectedTool.flatMap { tool in
            tool.isDashboardTool && (visibleTools?.contains(tool) ?? true) ? tool : nil
        }
        // Combines the single selectedTool filter with the broader visibleTools set the same
        // way the events-based path's toolFilterEvents/toolVisibleEvents narrowing does.
        let effectiveVisibleTools = selectedDashboardTool.map { Set([$0]) } ?? visibleTools

        let selectedDay = selectedCalendarDayID.flatMap { date(forDayID: $0, calendar: calendar) }
        let selectedDayID = selectedDay.map { dayID(for: $0, calendar: calendar) }
        let requestRange: DateRange
        if let selectedDay {
            let start = calendar.startOfDay(for: selectedDay)
            requestRange = DateRange(start: start, end: calendar.date(byAdding: .day, value: 1, to: start))
        } else {
            requestRange = cutoffDateRange(for: selectedPeriod, periodOffset: periodOffset, now: now, calendar: calendar)
        }

        // Every aggregate read below shares this one connection instead of each of the ~19
        // calls independently opening/closing its own: that used to mean one refresh could see
        // up to ~19 (or ~38, when a tool filter forces a filtered+unfiltered pass) independent
        // chances for a transient open failure to silently zero just that field, and no
        // guarantee the fields it did get were read from the same point-in-time view of the
        // database under concurrent writes from the importer process. Sharing one connection
        // (wrapped in a read transaction, see withDatabaseConnection) collapses that down to a
        // single open and a consistent read for the whole snapshot. If the shared connection
        // can't be opened at all, this returns nil instead of an empty snapshot: a nil here is
        // what lets the caller (buildSnapshotOutputFromSQL) tell "genuinely nothing to show" and
        // "couldn't read right now" apart, and keep showing the last known-good snapshot for the
        // latter instead of overwriting it with a blank one.
        //
        // When `database` is non-nil the caller owns both the connection and its transaction (the
        // filtered+unfiltered pair reads the same WAL snapshot); withDatabaseConnection then runs
        // the body directly on it without opening or nesting anything. The failureObserver extends
        // the same fail-closed contract past connection open: any single statement that fails to
        // prepare or step marks it, and the guard below discards the whole (partially-defaulted)
        // snapshot rather than publishing zeros for the fields that silently defaulted.
        let failureObserver = TokenUsageQueryFailureObserver()
        return usageStore.withDatabaseConnection(database, default: nil) { database in
        let dateBounds = usageStore.dashboardDateBounds(
            dashboardToolsOnly: dashboardToolsOnly,
            visibleTools: visibleTools,
            database: database,
            failureObserver: failureObserver
        )
        // Period tabs always total across every visible tool, independent of which single tool
        // chip is currently selected -- matches the original init reading periodFilterTotals
        // (computed the same tool-unfiltered way) directly, with no selectedTool narrowing.
        let periodFilterTotals = preloadedPeriodFilterTotals
            ?? usageStore.allPeriodInputScopeTotals(
                now: now,
                calendar: calendar,
                dashboardToolsOnly: dashboardToolsOnly,
                visibleTools: visibleTools,
                database: database,
                failureObserver: failureObserver
            )

        // One scan of the focused scope, grouped by every dimension the dashboard slices on.
        // The KPI totals, tool/project/model/task/stage/source rows and input accounting below
        // are exact roll-ups of these aggregate rows instead of a statement each.
        let aggregate = usageStore.loadDashboardGroupedAggregate(
            startingAt: requestRange.start,
            endingBefore: requestRange.end,
            dashboardToolsOnly: dashboardToolsOnly,
            visibleTools: effectiveVisibleTools,
            database: database,
            failureObserver: failureObserver
        )
        // The folder list comes from the whole selection; a folder without records in it
        // is not selectable, matching the events path.
        let projectTotals = aggregate.projectTotals()
        let projectID = selectedProjectID.flatMap { projectTotals[$0] == nil ? nil : $0 }
        let folderAggregate = aggregate.narrowed(to: TokenUsageDashboardDrilldown(projectID: projectID))

        // Work Items follow the folder but not the Work Item selected among them.
        var sessions: [TokenUsageDashboardSessionRow] = []
        if includesSessions || selectedSessionID != nil {
            var sessionAccumulator = TokenUsageDashboardSessionAccumulator()
            usageStore.forEachSessionSourceRow(
                startingAt: requestRange.start,
                endingBefore: requestRange.end,
                dashboardToolsOnly: dashboardToolsOnly,
                visibleTools: effectiveVisibleTools,
                projectID: projectID,
                calendar: calendar,
                database: database,
                failureObserver: failureObserver
            ) { sessionAccumulator.add($0) }
            sessions = sessionAccumulator.rows(
                inputScope: inputScope,
                language: language,
                localAliases: localAliases,
                calendar: calendar,
                now: now,
                locale: locale,
                timeZone: timeZone
            )
        }

        let sections = focusedSections(
            aggregate: folderAggregate,
            drilldown: TokenUsageDashboardDrilldown(projectID: projectID),
            range: requestRange,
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

        let periodFilters = TokenUsageDashboardPeriod.allCases.map { period -> TokenUsageDashboardPeriodFilter in
            let capturedPeriodTotal = periodFilterTotals[period]?.total(for: inputScope) ?? 0
            return TokenUsageDashboardPeriodFilter(
                period: period,
                title: period.title(language: language),
                detail: formatTokens(capturedPeriodTotal),
                isSelected: selectedDayID == nil && selectedPeriod == period
            )
        }

        // toolFilters' own totals/count intentionally ignore the single selectedTool narrowing
        // (only visibleTools) -- it needs the period+project scope shared by every tool chip,
        // not the one currently selected, matching how the original init's toolFilterEvents
        // (used for both allToolTotals and totalEvents here) is built from periodEvents without
        // any selectedTool filter applied. Without a selected tool that scope is the focused one.
        let toolTotals: [TokenUsageAITool: Int]
        let toolFilterScopeEventCount: Int
        if selectedDashboardTool == nil {
            toolTotals = folderAggregate.toolTotals().mapValues { $0.total(for: inputScope) }
            toolFilterScopeEventCount = folderAggregate.focusedTotals().eventCount
        } else {
            let toolScope = usageStore.loadDashboardToolScope(
                startingAt: requestRange.start,
                endingBefore: requestRange.end,
                dashboardToolsOnly: dashboardToolsOnly,
                visibleTools: visibleTools,
                projectID: projectID,
                database: database,
                failureObserver: failureObserver
            )
            toolTotals = toolScope.totals.mapValues { $0.total(for: inputScope) }
            toolFilterScopeEventCount = toolScope.eventCount
        }
        let toolFilters = Self.toolFilters(
            selectedTool: selectedDashboardTool,
            totals: toolTotals,
            totalEvents: toolFilterScopeEventCount,
            showAdvancedTools: showAdvancedTools,
            visibleTools: visibleTools,
            language: language
        )

        let projectFilters = Self.projectFiltersFromTotals(
            projectTotals,
            selectedProjectID: projectID,
            inputScope: inputScope,
            language: language
        )

        let comparisonTotalTokens: Int?
        // A folder view has no comparison: its events load covered only the
        // current period, and a whole-tool previous total would not compare like with like.
        if selectedDayID != nil || periodOffset != 0 || projectID != nil {
            comparisonTotalTokens = nil
        } else {
            comparisonTotalTokens = Self.comparisonTotal(
                usageStore: usageStore,
                selectedPeriod: selectedPeriod,
                inputScope: inputScope,
                now: now,
                calendar: calendar,
                dashboardToolsOnly: dashboardToolsOnly,
                visibleTools: effectiveVisibleTools,
                database: database,
                failureObserver: failureObserver
            )
        }

        let todayCalendarDayID = dayID(for: now, calendar: calendar)
        let calendarMonth = normalizedCalendarMonthStart(
            availableDateBounds: dateBounds,
            now: now,
            proposedMonthStart: calendarMonthStart ?? selectedDay.map { monthStart(for: $0, calendar: calendar) },
            calendar: calendar
        )
        let firstDataMonth = dateBounds.earliest.map { monthStart(for: $0, calendar: calendar) } ?? monthStart(for: now, calendar: calendar)
        let currentMonth = monthStart(for: now, calendar: calendar)
        let calendarMonthTitle = formatCalendarMonth(calendarMonth, locale: locale, timeZone: timeZone)
        let calendarWeekdayTitles = weekdayTitles(locale: locale)
        let canNavigatePreviousCalendarMonth = calendar.compare(calendarMonth, to: firstDataMonth, toGranularity: .month) == .orderedDescending
        let canNavigateNextCalendarMonth = calendar.compare(calendarMonth, to: currentMonth, toGranularity: .month) == .orderedAscending
        // Like periodFilters, the calendar heatmap totals are deliberately unfiltered by the
        // single selectedTool -- only by the broader visibleTools set -- matching how the
        // buildPair caller computes calendarDayTotals independent of selectedTool.
        let calendarDayInputScopeTotals = usageStore.dashboardDayInputScopeTotals(
            startingAt: calendarMonth,
            endingBefore: calendar.date(byAdding: .month, value: 1, to: calendarMonth) ?? calendarMonth,
            calendar: calendar,
            dashboardToolsOnly: dashboardToolsOnly,
            visibleTools: visibleTools,
            database: database,
            failureObserver: failureObserver
        )
        let calendarDays = Self.calendarDays(
            events: [],
            monthStart: calendarMonth,
            selectedCalendarDayID: selectedDayID,
            todayCalendarDayID: todayCalendarDayID,
            calendar: calendar,
            locale: locale,
            timeZone: timeZone,
            dayTokenTotals: calendarDayInputScopeTotals.mapValues { $0.total(for: inputScope) },
            rawDayTokenTotals: calendarDayInputScopeTotals.mapValues(\.includeCache)
        )

        // A navigated folder view reports only what its own window holds.
        let boundsLastUpdated = selectedDayID != nil || (periodOffset != 0 && projectID != nil)
        let lastUpdated = usageStore.lastUpdatedByTool(
            startingAt: boundsLastUpdated ? requestRange.start : nil,
            endingBefore: boundsLastUpdated ? requestRange.end : nil,
            dashboardToolsOnly: dashboardToolsOnly,
            visibleTools: visibleTools,
            database: database,
            failureObserver: failureObserver
        )
        let overallLastUpdated = lastUpdated.values.max()

        let canNavigatePreviousPeriod: Bool
        let canNavigateNextPeriod: Bool
        if selectedDayID != nil {
            canNavigatePreviousPeriod = false
            canNavigateNextPeriod = false
        } else if let earliestDate = dateBounds.earliest {
            if let currentStart = requestRange.start {
                canNavigatePreviousPeriod = earliestDate < currentStart
            } else {
                let nowYear = calendar.component(.year, from: now)
                var currentYearComponents = DateComponents()
                currentYearComponents.year = nowYear
                currentYearComponents.month = 1
                currentYearComponents.day = 1
                currentYearComponents.hour = 0
                currentYearComponents.minute = 0
                currentYearComponents.second = 0
                if let startOfCurrentYear = calendar.date(from: currentYearComponents) {
                    canNavigatePreviousPeriod = earliestDate < startOfCurrentYear
                } else {
                    canNavigatePreviousPeriod = false
                }
            }
            canNavigateNextPeriod = periodOffset < 0
        } else {
            canNavigatePreviousPeriod = false
            canNavigateNextPeriod = false
        }

        // Any statement above that failed to prepare or step silently returned its empty default,
        // leaving a snapshot that mixes real fields with zeroed ones. Discard the whole thing so
        // buildSnapshotOutputFromSQL keeps the last known-good snapshot instead of publishing that
        // partial blank -- the same fail-closed contract as a connection that never opened.
        if failureObserver.didFail {
            return nil
        }

        let snapshot = TokenUsageDashboardSnapshot(
            eventCount: sections.eventCount,
            totalTokens: sections.totalTokens,
            kpis: sections.kpis,
            periodFilters: periodFilters,
            toolFilters: toolFilters,
            projectFilters: projectFilters,
            selectedProjectID: projectID,
            toolRows: sections.toolRows,
            modelRows: sections.modelRows,
            workflowUsage: sections.workflowUsage,
            inputAccounting: sections.inputAccounting,
            taskRows: sections.taskRows,
            stageRows: sections.stageRows,
            sourceRows: sections.sourceRows,
            sessions: sessions,
            selectedSession: nil,
            trendBuckets: sections.trendBuckets,
            calendarDays: calendarDays,
            calendarMonthTitle: calendarMonthTitle,
            calendarWeekdayTitles: calendarWeekdayTitles,
            selectedCalendarDayID: selectedDayID,
            selectedCalendarDayTitle: selectedDayID.flatMap {
                formatCalendarDayID($0, calendar: calendar, locale: locale, timeZone: timeZone)
            },
            todayCalendarDayID: todayCalendarDayID,
            todayCalendarDayTitle: formatCalendarDayTitle(now, locale: locale, timeZone: timeZone),
            canNavigatePreviousCalendarMonth: canNavigatePreviousCalendarMonth,
            canNavigateNextCalendarMonth: canNavigateNextCalendarMonth,
            codexLastUpdated: lastUpdated[.codex],
            claudeLastUpdated: lastUpdated[.claude],
            antigravityLastUpdated: lastUpdated[.antigravity],
            grokLastUpdated: lastUpdated[.grok],
            overallLastUpdated: overallLastUpdated,
            codexLastUpdatedString: lastUpdated[.codex].map {
                formatLocalTimestamp($0, now: now, calendar: calendar, locale: locale, timeZone: timeZone)
            },
            claudeLastUpdatedString: lastUpdated[.claude].map {
                formatLocalTimestamp($0, now: now, calendar: calendar, locale: locale, timeZone: timeZone)
            },
            antigravityLastUpdatedString: lastUpdated[.antigravity].map {
                formatLocalTimestamp($0, now: now, calendar: calendar, locale: locale, timeZone: timeZone)
            },
            grokLastUpdatedString: lastUpdated[.grok].map {
                formatLocalTimestamp($0, now: now, calendar: calendar, locale: locale, timeZone: timeZone)
            },
            overallLastUpdatedString: overallLastUpdated.map {
                formatLocalTimestamp($0, now: now, calendar: calendar, locale: locale, timeZone: timeZone)
            },
            comparisonTotalTokens: comparisonTotalTokens,
            canNavigatePreviousPeriod: canNavigatePreviousPeriod,
            canNavigateNextPeriod: canNavigateNextPeriod
        )
        guard let selectedSessionID else { return snapshot }
        return focusingSQLWorkItem(
            selectedSessionID,
            in: snapshot,
            usageStore: usageStore,
            selectedTool: selectedTool,
            selectedPeriod: selectedPeriod,
            selectedCalendarDayID: selectedCalendarDayID,
            periodOffset: periodOffset,
            inputScope: inputScope,
            language: language,
            showAdvancedTools: showAdvancedTools,
            visibleTools: visibleTools,
            now: now,
            calendar: calendar,
            locale: locale,
            timeZone: timeZone,
            database: database
        )
        }
    }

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
            // A Work Item is one folder, task and stage on one local day. Its row names the
            // folder; the rest of the key comes from reading that folder's rows again.
            var accumulator = TokenUsageDashboardSessionAccumulator()
            usageStore.forEachSessionSourceRow(
                startingAt: requestRange.start,
                endingBefore: requestRange.end,
                dashboardToolsOnly: dashboardToolsOnly,
                visibleTools: effectiveVisibleTools,
                projectID: row.projectID,
                calendar: calendar,
                database: database,
                failureObserver: failureObserver
            ) { accumulator.add($0) }
            guard !failureObserver.didFail else { return nil }
            guard let key = accumulator.key(forID: sessionID),
                  let day = date(forDayID: key.dayBucket, calendar: calendar)
            else { return base }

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

            var snapshot = base
            snapshot.eventCount = sections.eventCount
            snapshot.totalTokens = sections.totalTokens
            snapshot.kpis = sections.kpis
            snapshot.toolRows = sections.toolRows
            snapshot.modelRows = sections.modelRows
            snapshot.workflowUsage = sections.workflowUsage
            snapshot.inputAccounting = sections.inputAccounting
            snapshot.taskRows = sections.taskRows
            snapshot.stageRows = sections.stageRows
            snapshot.sourceRows = sections.sourceRows
            snapshot.trendBuckets = sections.trendBuckets
            snapshot.selectedSession = row
            snapshot.comparisonTotalTokens = nil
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
    static func comparisonTotal(
        usageStore: TokenUsageStore,
        selectedPeriod: TokenUsageDashboardPeriod,
        inputScope: TokenUsageInputScope,
        now: Date,
        calendar: Calendar,
        dashboardToolsOnly: Bool,
        visibleTools: Set<TokenUsageAITool>?,
        database: OpaquePointer,
        failureObserver: TokenUsageQueryFailureObserver? = nil
    ) -> Int? {
        switch selectedPeriod {
        case .today:
            let todayStart = calendar.startOfDay(for: now)
            let yesterdayStart = calendar.date(byAdding: .day, value: -1, to: todayStart) ?? todayStart
            return usageStore.comparisonTokenTotal(
                startingAt: yesterdayStart,
                endingBefore: todayStart,
                inputScope: inputScope,
                dashboardToolsOnly: dashboardToolsOnly,
                visibleTools: visibleTools,
                database: database,
                failureObserver: failureObserver
            )
        case .sevenDays:
            let sevenDaysAgo = periodStartDate(dayCount: 7, now: now, calendar: calendar)
            let fourteenDaysAgo = calendar.date(byAdding: .day, value: -7, to: sevenDaysAgo) ?? sevenDaysAgo
            return usageStore.comparisonTokenTotal(
                startingAt: fourteenDaysAgo,
                endingBefore: sevenDaysAgo,
                inputScope: inputScope,
                dashboardToolsOnly: dashboardToolsOnly,
                visibleTools: visibleTools,
                database: database,
                failureObserver: failureObserver
            )
        case .thirtyDays:
            let thirtyDaysAgo = periodStartDate(dayCount: 30, now: now, calendar: calendar)
            let sixtyDaysAgo = calendar.date(byAdding: .day, value: -30, to: thirtyDaysAgo) ?? thirtyDaysAgo
            return usageStore.comparisonTokenTotal(
                startingAt: sixtyDaysAgo,
                endingBefore: thirtyDaysAgo,
                inputScope: inputScope,
                dashboardToolsOnly: dashboardToolsOnly,
                visibleTools: visibleTools,
                database: database,
                failureObserver: failureObserver
            )
        case .all:
            return nil
        }
    }

    /// Mirrors TokenUsageDashboardSnapshot.projectFilters(events:...), but built directly from
    /// pre-grouped SQL totals instead of grouping raw events.
    static func projectFiltersFromTotals(
        _ totals: [String: (eventCount: Int, totals: TokenUsageInputScopeTotals)],
        selectedProjectID: String?,
        inputScope: TokenUsageInputScope,
        language: TokenMeteringLanguage
    ) -> [TokenUsageDashboardProjectFilter] {
        let totalTokens = totals.values.reduce(0) { $0 + $1.totals.total(for: inputScope) }
        let totalEvents = totals.values.reduce(0) { $0 + $1.eventCount }
        let allFilter = TokenUsageDashboardProjectFilter(
            projectID: nil,
            title: TokenMeteringL10n.text(.allFolders, language: language),
            detail: TokenMeteringL10n.eventsTokensDetail(
                eventCount: totalEvents,
                tokens: formatTokens(totalTokens),
                language: language
            ),
            isSelected: selectedProjectID == nil
        )
        let projectRows = totals.map { projectID, value in
            TokenUsageDashboardProjectFilter(
                projectID: projectID,
                title: projectTitle(projectID, language: language),
                detail: formatTokens(value.totals.total(for: inputScope)),
                isSelected: selectedProjectID == projectID
            )
        }.sorted { lhs, rhs in
            let lhsRank = lhs.projectID == "project_global" ? 0 : 1
            let rhsRank = rhs.projectID == "project_global" ? 0 : 1
            if lhsRank != rhsRank {
                return lhsRank < rhsRank
            }
            if lhs.title != rhs.title {
                return lhs.title < rhs.title
            }
            return (lhs.projectID ?? "") < (rhs.projectID ?? "")
        }

        return [allFilter] + projectRows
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

private struct TokenUsageDashboardFocusedSections {
    let eventCount: Int
    let totalTokens: Int
    let kpis: [TokenUsageDashboardKPI]
    let inputAccounting: TokenUsageDashboardInputAccounting
    let toolRows: [TokenUsageDashboardBarRow]
    let modelRows: [TokenUsageDashboardBarRow]
    let taskRows: [TokenUsageDashboardBarRow]
    let stageRows: [TokenUsageDashboardBarRow]
    let sourceRows: [TokenUsageDashboardBarRow]
    let workflowUsage: TokenUsageDashboardWorkflowUsage
    let trendBuckets: [TokenUsageDashboardTrendBucket]
}

private extension TokenUsageDashboardSnapshot {
    /// Everything that follows the focused records: one folder, one Work Item, or all of them.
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
        let eventCount = focused.eventCount
        let totalTokens = focused.totalTokens
        let inputTokens = focused.inputTokens
        let outputTokens = focused.outputTokens
        // Mirrors the original init's capturedUsageTokens: raw totalTokens for .includeCache,
        // the exact fresh (output + uncached input) sum for .freshOnly. Used as the denominator
        // for tool/model/task/stage rows -- unlike the totalTokens KPI, which always stays raw.
        let usageTokensTotal = inputScope == .includeCache ? totalTokens : focused.exactFreshTotalTokens

        let kpis = [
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
        let inputAccounting = TokenUsageDashboardInputAccounting(
            rows: inputAccountingRows,
            rawInputTokens: inputTokens,
            exactFreshInputTokens: accountingTotals[.uncachedInput, default: 0]
        )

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

        let workflowUsage: TokenUsageDashboardWorkflowUsage
        if eventCount == 0 {
            workflowUsage = TokenUsageDashboardWorkflowUsage(rows: [])
        } else {
            let workRatio = chartRatio(tokens: focused.assistedEventCount, totalTokens: eventCount)
            let tokenRatio = chartRatio(tokens: focused.assistedTotalTokens, totalTokens: totalTokens)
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
            eventCount: eventCount,
            totalTokens: totalTokens,
            kpis: kpis,
            inputAccounting: inputAccounting,
            toolRows: toolRows,
            modelRows: modelRows,
            taskRows: taskRows,
            stageRows: stageRows,
            sourceRows: sourceRows,
            workflowUsage: workflowUsage,
            trendBuckets: trendBuckets
        )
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
