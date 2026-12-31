import Foundation
import SQLite3

extension TokenUsageStore {
    func loadAllPeriodTotalTokens(
        now: Date,
        calendar: Calendar,
        dashboardToolsOnly: Bool,
        visibleTools: Set<TokenUsageAITool>? = nil,
        database: OpaquePointer,
        failureObserver: TokenUsageQueryFailureObserver? = nil
    ) -> [TokenUsageDashboardPeriod: TokenUsageInputScopeTotals] {
        let todayRange = TokenUsageDashboardSnapshot.cutoffDateRange(for: .today, periodOffset: 0, now: now, calendar: calendar)
        let sevenRange = TokenUsageDashboardSnapshot.cutoffDateRange(for: .sevenDays, periodOffset: 0, now: now, calendar: calendar)
        let thirtyRange = TokenUsageDashboardSnapshot.cutoffDateRange(for: .thirtyDays, periodOffset: 0, now: now, calendar: calendar)

        guard let todayStart = todayRange.start, let todayEnd = todayRange.end,
              let sevenStart = sevenRange.start, let sevenEnd = sevenRange.end,
              let thirtyStart = thirtyRange.start, let thirtyEnd = thirtyRange.end
        else {
            let allTotals = loadDashboardCountAndTotal(
                dashboardToolsOnly: dashboardToolsOnly,
                visibleTools: visibleTools,
                database: database,
                failureObserver: failureObserver
            )
            return [
                .today: .zero,
                .sevenDays: .zero,
                .thirtyDays: .zero,
                .all: TokenUsageInputScopeTotals(
                    includeCache: allTotals.totalTokens,
                    freshOnly: allTotals.exactFreshTotalTokens
                )
            ]
        }

        guard let today = loadDashboardPeriodTotalsFromDailyRollup(
            startingAt: todayStart,
            endingBefore: todayEnd,
            dashboardToolsOnly: dashboardToolsOnly,
            visibleTools: visibleTools,
            database: database,
            failureObserver: failureObserver
        ), let sevenDays = loadDashboardPeriodTotalsFromDailyRollup(
            startingAt: sevenStart,
            endingBefore: sevenEnd,
            dashboardToolsOnly: dashboardToolsOnly,
            visibleTools: visibleTools,
            database: database,
            failureObserver: failureObserver
        ), let thirtyDays = loadDashboardPeriodTotalsFromDailyRollup(
            startingAt: thirtyStart,
            endingBefore: thirtyEnd,
            dashboardToolsOnly: dashboardToolsOnly,
            visibleTools: visibleTools,
            database: database,
            failureObserver: failureObserver
        ), let all = loadDashboardDailyRollupTotals(
            dashboardToolsOnly: dashboardToolsOnly,
            visibleTools: visibleTools,
            database: database,
            failureObserver: failureObserver
        ) else {
            return [:]
        }

        return [.today: today, .sevenDays: sevenDays, .thirtyDays: thirtyDays, .all: all]
    }

    func loadTotalTokens(
        startingAt startDate: Date,
        endingBefore endDate: Date,
        dashboardToolsOnly: Bool,
        database: OpaquePointer
    ) -> Int {
        var sql = """
        SELECT COALESCE(SUM(total_tokens), 0)
        FROM token_usage_events
        WHERE created_at >= ? AND created_at < ?
        """
        if dashboardToolsOnly {
            sql += " AND ai_tool IN ('codex', 'claude', 'antigravity', 'grok')"
        }

        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK,
              let statement
        else {
            return 0
        }
        defer { sqlite3_finalize(statement) }

        let startValue = ISO8601DateFormatter.tokenUsage.string(from: startDate)
        let endValue = ISO8601DateFormatter.tokenUsage.string(from: endDate)
        sqlite3_bind_text(statement, 1, startValue, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(statement, 2, endValue, -1, SQLITE_TRANSIENT)

        guard sqlite3_step(statement) == SQLITE_ROW else {
            return 0
        }

        return Int(sqlite3_column_int64(statement, 0))
    }

    func loadDashboardDayTokenTotals(
        startingAt startDate: Date,
        endingBefore endDate: Date,
        calendar: Calendar,
        dashboardToolsOnly: Bool,
        visibleTools: Set<TokenUsageAITool>? = nil,
        database: OpaquePointer,
        failureObserver: TokenUsageQueryFailureObserver? = nil
    ) -> [String: TokenUsageInputScopeTotals] {
        guard startDate < endDate else { return [:] }
        func failedRead() -> [String: TokenUsageInputScopeTotals] {
            failureObserver?.markFailure()
            return [:]
        }
        let filter = Self.dashboardToolCondition(
            dashboardToolsOnly: dashboardToolsOnly, visibleTools: visibleTools
        ).map { " AND \($0)" } ?? ""
        let rangeSQL = """
        SELECT COUNT(*), COALESCE(SUM(total_tokens), 0),
               COALESCE(SUM(\(Self.dashboardFreshTokenSQL)), 0)
        FROM token_usage_events
        WHERE created_at >= ? AND created_at < ?\(filter)
        """
        let daySQL = """
        SELECT SUM(event_count), SUM(total_tokens), SUM(fresh_tokens)
        FROM \(Self.dashboardDailyRollupTable)
        WHERE utc_day = ?\(filter)
        """
        var rangeStatement: OpaquePointer?
        var dayStatement: OpaquePointer?
        defer {
            sqlite3_finalize(rangeStatement)
            sqlite3_finalize(dayStatement)
        }
        guard sqlite3_prepare_v2(database, rangeSQL, -1, &rangeStatement, nil) == SQLITE_OK,
              sqlite3_prepare_v2(database, daySQL, -1, &dayStatement, nil) == SQLITE_OK,
              let rangeStatement, let dayStatement
        else { return failedRead() }

        var totals = [String: TokenUsageInputScopeTotals]()
        func add(_ part: CalendarTotals, at date: Date) {
            guard part.count > 0 else { return }
            let key = TokenUsageDashboardSnapshot.dayID(for: date, calendar: calendar)
            let previous = totals[key, default: .zero]
            totals[key] = TokenUsageInputScopeTotals(
                includeCache: previous.includeCache + part.raw,
                freshOnly: previous.freshOnly + part.fresh
            )
        }

        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        var cursor = startDate
        while cursor < endDate {
            guard let utcDay = utc.dateInterval(of: .day, for: cursor),
                  let localDay = calendar.dateInterval(of: .day, for: cursor),
                  utcDay.end > cursor, localDay.end > cursor
            else { return failedRead() }

            // Only subtract within a complete UTC day containing at most one local
            // midnight. For clipped edges or unusual transitions, read exact slices.
            let split = localDay.end
            let hasOneOrNoSplits = split >= utcDay.end
                || (calendar.dateInterval(of: .day, for: split)?.end ?? split) >= utcDay.end
            guard cursor == utcDay.start, utcDay.end <= endDate, hasOneOrNoSplits else {
                let end = min(split, utcDay.end, endDate)
                guard let part = CalendarTotals.read(rangeStatement, from: cursor, to: end) else { return failedRead() }
                add(part, at: cursor)
                cursor = end
                continue
            }

            guard let whole = CalendarTotals.read(dayStatement, from: cursor) else { return failedRead() }
            if split >= utcDay.end || whole.count == 0 {
                add(whole, at: cursor)
            } else {
                // The rollup and raw rows share the caller's read transaction.
                // Scan just the shorter side and derive the other by subtraction.
                let leftIsShorter = split.timeIntervalSince(cursor) <= utcDay.end.timeIntervalSince(split)
                let start = leftIsShorter ? cursor : split
                let end = leftIsShorter ? split : utcDay.end
                guard let part = CalendarTotals.read(rangeStatement, from: start, to: end),
                      part.count <= whole.count, part.raw <= whole.raw, part.fresh <= whole.fresh
                else { return failedRead() }
                add(part, at: start)
                add(whole.subtracting(part), at: leftIsShorter ? split : cursor)
            }
            cursor = utcDay.end
        }
        return totals
    }

    private struct CalendarTotals {
        let count: Int
        let raw: Int
        let fresh: Int

        func subtracting(_ part: Self) -> Self {
            Self(count: count - part.count, raw: raw - part.raw, fresh: fresh - part.fresh)
        }

        static func read(_ statement: OpaquePointer, from start: Date, to end: Date? = nil) -> Self? {
            let stamp = ISO8601DateFormatter.tokenUsage.string(from: start)
            let key = end == nil ? String(stamp.prefix(10)) : stamp
            guard sqlite3_bind_text(statement, 1, key, -1, SQLITE_TRANSIENT) == SQLITE_OK else { return nil }
            if let end {
                let upper = ISO8601DateFormatter.tokenUsage.string(from: end)
                guard sqlite3_bind_text(statement, 2, upper, -1, SQLITE_TRANSIENT) == SQLITE_OK else { return nil }
            }
            guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
            let result = Self(
                count: Int(sqlite3_column_int64(statement, 0)),
                raw: Int(sqlite3_column_int64(statement, 1)),
                fresh: Int(sqlite3_column_int64(statement, 2))
            )
            guard sqlite3_step(statement) == SQLITE_DONE, sqlite3_reset(statement) == SQLITE_OK else { return nil }
            return result
        }
    }

    static func dashboardWhereClause(
        startingAt startDate: Date?,
        endingBefore endDate: Date?,
        dashboardToolsOnly: Bool,
        visibleTools: Set<TokenUsageAITool>? = nil
    ) -> String {
        var conditions = [String]()
        if startDate != nil, endDate != nil {
            conditions.append("created_at >= ? AND created_at < ?")
        }
        if let toolCondition = dashboardToolCondition(
            dashboardToolsOnly: dashboardToolsOnly,
            visibleTools: visibleTools
        ) {
            conditions.append(toolCondition)
        }
        guard !conditions.isEmpty else {
            return ""
        }
        return "WHERE \(conditions.joined(separator: " AND "))"
    }

    /// The tools a dashboard query is scoped to, or nil when it is not scoped by tool.
    static func dashboardToolList(
        dashboardToolsOnly: Bool,
        visibleTools: Set<TokenUsageAITool>? = nil
    ) -> [TokenUsageAITool]? {
        if let visibleTools {
            return visibleTools
                .filter { !dashboardToolsOnly || $0.isDashboardTool }
                .sorted { $0.rawValue < $1.rawValue }
        }
        return dashboardToolsOnly ? TokenUsageAITool.dashboardTools : nil
    }

    static func dashboardToolCondition(
        dashboardToolsOnly: Bool,
        visibleTools: Set<TokenUsageAITool>? = nil
    ) -> String? {
        guard let tools = dashboardToolList(dashboardToolsOnly: dashboardToolsOnly, visibleTools: visibleTools) else {
            return nil
        }
        guard !tools.isEmpty else {
            return "0=1"
        }
        let rawValues = tools
            .map { "'\($0.rawValue)'" }
            .joined(separator: ", ")
        return "ai_tool IN (\(rawValues))"
    }

    static func bindDashboardDateRange(
        startingAt startDate: Date?,
        endingBefore endDate: Date?,
        statement: OpaquePointer
    ) {
        guard let startDate, let endDate else {
            return
        }

        let startValue = ISO8601DateFormatter.tokenUsage.string(from: startDate)
        let endValue = ISO8601DateFormatter.tokenUsage.string(from: endDate)
        sqlite3_bind_text(statement, 1, startValue, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(statement, 2, endValue, -1, SQLITE_TRANSIENT)
    }

    static func normalizedCreatedAt(_ createdAt: String) -> String? {
        guard let date = ISO8601DateFormatter.parseTokenUsageDate(from: createdAt) else {
            return nil
        }

        return ISO8601DateFormatter.tokenUsage.string(from: date)
    }

}
