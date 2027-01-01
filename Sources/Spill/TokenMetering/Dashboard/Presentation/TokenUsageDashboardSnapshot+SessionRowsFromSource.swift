import Foundation

/// Folds SQL source rows into work items one row at a time, so memory follows the number
/// of work items rather than the number of (run, quarter hour) slices behind them.
struct TokenUsageDashboardSessionAccumulator {
    fileprivate struct Group {
        var totalTokens = 0
        var freshTokens = 0
        var latencyMS = 0
        var eventCount = 0
        var latestDate: Date?
        var latestRawCreatedAt = ""
        var runIDs = Set<String>()
    }

    private var groups = [TokenUsageDashboardWorkItemKey: Group]()

    mutating func add(_ row: TokenUsageDashboardSessionSourceRow) {
        let key = TokenUsageDashboardWorkItemKey(
            projectID: row.projectID,
            taskType: row.taskType,
            stage: row.stage,
            dayBucket: row.dayBucket
        )
        groups[key, default: Group()].add(row)
    }

    func key(forID id: String) -> TokenUsageDashboardWorkItemKey? {
        groups.keys.first { $0.id == id }
    }

    /// Mirrors sessionRows(events:...) in TokenUsageDashboardSnapshot+Aggregation.swift exactly.
    /// Any change to the grouping, sort, or formatting rules here must be mirrored in the other
    /// function (and vice versa) until one replaces the other.
    func rows(
        inputScope: TokenUsageInputScope,
        language: TokenMeteringLanguage,
        localAliases: [String: String],
        calendar: Calendar,
        now: Date,
        locale: Locale,
        timeZone: TimeZone
    ) -> [TokenUsageDashboardSessionRow] {
        groups
            .map { key, group in
                autoreleasepool {
                    let totalT = inputScope == .includeCache ? group.totalTokens : group.freshTokens
                    let latestRaw = group.latestDate.map { ISO8601DateFormatter.tokenUsage.string(from: $0) }
                        ?? group.latestRawCreatedAt
                    let latestDisplay = group.latestDate.map {
                        TokenUsageDashboardSnapshot.formatLocalTimestamp(
                            $0, now: now, calendar: calendar, locale: locale, timeZone: timeZone
                        )
                    } ?? latestRaw

                    return (
                        row: TokenUsageDashboardSessionRow(
                            id: key.id,
                            runID: key.id,
                            projectID: key.projectID,
                            projectTitle: TokenUsageDashboardSnapshot.projectTitle(key.projectID, language: language),
                            title: localAliases[key.id]
                                ?? TokenUsageDashboardSnapshot.workItemTitle(key: key, language: language),
                            value: TokenUsageDashboardSnapshot.formatTokens(totalT),
                            detail: TokenMeteringL10n.spansDetail(
                                spanCount: group.eventCount,
                                latencyMS: group.latencyMS > 0 ? group.latencyMS : nil,
                                latest: latestDisplay,
                                language: language
                            ),
                            eventCount: group.eventCount
                        ),
                        latest: latestRaw,
                        totalTokens: totalT,
                        spanCount: group.eventCount,
                        runCount: group.runIDs.count
                    )
                }
            }
            .sorted { lhs, rhs in
                if lhs.latest != rhs.latest {
                    return lhs.latest > rhs.latest
                }
                if lhs.totalTokens != rhs.totalTokens {
                    return lhs.totalTokens > rhs.totalTokens
                }
                if lhs.spanCount != rhs.spanCount {
                    return lhs.spanCount > rhs.spanCount
                }
                if lhs.runCount != rhs.runCount {
                    return lhs.runCount > rhs.runCount
                }
                return lhs.row.title < rhs.row.title
            }
            .map(\.row)
    }
}

private extension TokenUsageDashboardSessionAccumulator.Group {
    mutating func add(_ row: TokenUsageDashboardSessionSourceRow) {
        totalTokens += row.totalTokens
        freshTokens += row.freshTokens
        latencyMS += row.latencyMS
        eventCount += row.eventCount
        if let createdAt = row.createdAt {
            latestDate = latestDate.map { max($0, createdAt) } ?? createdAt
        }
        latestRawCreatedAt = max(latestRawCreatedAt, row.rawCreatedAt)
        runIDs.insert(row.runID)
    }
}

extension TokenUsageDashboardSnapshot {
    static func sessionRows(
        sourceRows: [TokenUsageDashboardSessionSourceRow],
        inputScope: TokenUsageInputScope,
        language: TokenMeteringLanguage,
        localAliases: [String: String],
        calendar: Calendar,
        now: Date,
        locale: Locale,
        timeZone: TimeZone
    ) -> [TokenUsageDashboardSessionRow] {
        var accumulator = TokenUsageDashboardSessionAccumulator()
        for row in sourceRows {
            accumulator.add(row)
        }
        return accumulator.rows(
            inputScope: inputScope, language: language, localAliases: localAliases,
            calendar: calendar, now: now, locale: locale, timeZone: timeZone
        )
    }
}
