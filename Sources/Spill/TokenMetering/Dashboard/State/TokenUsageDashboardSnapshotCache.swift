import Foundation

/// Recently shown snapshots, so returning to a selection shows its numbers at once
/// while a fresh build runs behind them. Bounded by Work Item rows, which are what a
/// snapshot's size follows.
struct TokenUsageDashboardSnapshotCache {
    static let maximumEntries = 8
    static let maximumSessionRows = 40_000

    struct Key: Equatable {
        let scope: TokenUsageDashboardSelectionScope
        let inputScope: TokenUsageInputScope
        let language: TokenMeteringLanguage
        let localAliases: [String: String]
        let showAdvancedTools: Bool
        let visibleAITools: Set<TokenUsageAITool>?
        /// Relative windows such as Today move with the day.
        let todayStart: Date
        let calendarMonthStart: Date?
        let timeZone: TimeZone

        init(scope: TokenUsageDashboardSelectionScope, request: TokenUsageDashboardBuildRequest, calendarMonthStart: Date?) {
            self.scope = scope
            inputScope = request.inputScope
            language = request.language
            localAliases = request.localAliases
            showAdvancedTools = request.showAdvancedTools
            visibleAITools = request.visibleAITools
            todayStart = request.calendar.startOfDay(for: request.now)
            self.calendarMonthStart = calendarMonthStart
            timeZone = request.calendar.timeZone
        }
    }

    struct Entry {
        let key: Key
        let pair: TokenUsageDashboardSnapshotPair
        let unfilteredScope: TokenUsageDashboardUnfilteredScope?

        var sessionRows: Int {
            // Without a tool or folder filter both halves share one array.
            key.scope.tool == nil && key.scope.projectID == nil
                ? pair.filtered.sessions.count
                : pair.filtered.sessions.count + pair.unfiltered.sessions.count
        }
    }

    /// Oldest first.
    private var entries: [Entry] = []

    mutating func store(_ entry: Entry) {
        entries.removeAll { $0.key == entry.key }
        guard entry.sessionRows <= Self.maximumSessionRows else {
            return
        }
        entries.append(entry)
        while entries.count > Self.maximumEntries
            || entries.reduce(0, { $0 + $1.sessionRows }) > Self.maximumSessionRows {
            entries.removeFirst()
        }
    }

    func entry(for key: Key) -> Entry? {
        entries.last { $0.key == key }
    }

    mutating func removeAll() {
        entries.removeAll()
    }
}
