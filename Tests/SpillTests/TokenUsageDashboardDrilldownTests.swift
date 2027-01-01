import Foundation
import XCTest
@testable import Spill

/// Folder and Work Item views are aggregated in the database. Each must read exactly as the
/// events path over the records of the same period would. Temporary stores only.
final class TokenUsageDashboardDrilldownTests: XCTestCase {
    private struct Window {
        let name: String
        var period: TokenUsageDashboardPeriod = .all
        var offset = 0
        var day: String?
    }

    func testFolderAndWorkItemViewsMatchTheEventPathForEverySelection() throws {
        var calendar = Calendar.autoupdatingCurrent
        calendar.firstWeekday = 1
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 1, day: 3, hour: 15)))
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DashboardDrilldown-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let usageStore = TokenUsageStore(fileURL: directory.appendingPathComponent("events.json"))
        try usageStore.replaceEvents(Self.events(now: now, calendar: calendar))

        let windows = [
            Window(name: "today", period: .today),
            Window(name: "7 days across the new year", period: .sevenDays),
            Window(name: "30 days", period: .thirtyDays),
            Window(name: "all"),
            Window(name: "previous 30 days", period: .thirtyDays, offset: -1),
            Window(name: "previous year", offset: -1),
            Window(name: "last day of the year", day: "2026-12-31"),
            Window(name: "first day of the year", day: "2027-01-01")
        ]
        let tools: [TokenUsageAITool?] = [nil, .codex, .claude]
        let visibilities: [Set<TokenUsageAITool>?] = [nil, [.codex, .antigravity]]
        let folders: [String?] = [nil, "project_a", "project_global", "project_missing"]
        var compared = 0
        var focused = 0

        for window in windows {
            let range: TokenUsageDashboardSnapshot.DateRange
            if let day = window.day {
                let start = try XCTUnwrap(TokenUsageDashboardSnapshot.date(forDayID: day, calendar: calendar))
                range = .init(start: start, end: calendar.date(byAdding: .day, value: 1, to: start))
            } else {
                range = TokenUsageDashboardSnapshot.cutoffDateRange(
                    for: window.period, periodOffset: window.offset, now: now, calendar: calendar
                )
            }
            let loaded = usageStore.loadEvents(startingAt: range.start, endingBefore: range.end)
            for visible in visibilities {
                let periodTotals = usageStore.allPeriodInputScopeTotals(
                    now: now, calendar: calendar, dashboardToolsOnly: true, visibleTools: visible
                )
                let bounds = usageStore.dashboardDateBounds(dashboardToolsOnly: true, visibleTools: visible)
                let month = TokenUsageDashboardSnapshot.monthStart(
                    for: window.day.flatMap { TokenUsageDashboardSnapshot.date(forDayID: $0, calendar: calendar) } ?? now,
                    calendar: calendar
                )
                let dayTotals = usageStore.dashboardDayInputScopeTotals(
                    startingAt: month,
                    endingBefore: calendar.date(byAdding: .month, value: 1, to: month) ?? month,
                    calendar: calendar, dashboardToolsOnly: true, visibleTools: visible
                )
                for tool in tools {
                    for folder in folders {
                        for inputScope in [TokenUsageInputScope.includeCache, .freshOnly] {
                            func expected(session: String?) -> TokenUsageDashboardSnapshot {
                                TokenUsageDashboardSnapshot(
                                    events: loaded, selectedTool: tool, selectedPeriod: window.period,
                                    selectedCalendarDayID: window.day, selectedProjectID: folder,
                                    selectedSessionID: session, language: .english, visibleTools: visible,
                                    now: now, calendarMonthStart: month, periodFilterTotals: periodTotals,
                                    availableDateBounds: bounds, periodOffset: window.offset,
                                    inputScope: inputScope, calendar: calendar, calendarDayTotals: dayTotals
                                )
                            }
                            func actual(session: String?) -> TokenUsageDashboardSnapshot? {
                                TokenUsageDashboardSnapshot.buildFromSQLAggregates(
                                    usageStore: usageStore, selectedTool: tool, selectedPeriod: window.period,
                                    selectedCalendarDayID: window.day, selectedProjectID: folder,
                                    selectedSessionID: session, inputScope: inputScope, language: .english,
                                    visibleTools: visible, now: now, calendarMonthStart: month,
                                    periodOffset: window.offset, calendar: calendar
                                )
                            }
                            let name = "\(window.name) tool=\(tool?.rawValue ?? "all") folder=\(folder ?? "all") "
                                + "\(inputScope) visible=\(visible?.count ?? 0)"
                            let base = try XCTUnwrap(actual(session: nil), name)
                            var sessions: [String?] = [nil, "work-missing"]
                            let ids = base.sessions.map(\.id)
                            if !ids.isEmpty {
                                sessions += Set([ids[0], ids[ids.count / 2], ids[ids.count - 1]]).map { $0 }
                            }
                            for session in sessions {
                                var reference = expected(session: session)
                                let snapshot = try XCTUnwrap(session == nil ? base : actual(session: session), name)
                                compared += 1
                                // The all-folders view was already aggregated in the database,
                                // which also reads beyond the shown window for its comparison
                                // and "last updated" times. That behaviour is unchanged.
                                if snapshot.selectedSession == nil, snapshot.selectedProjectID == nil {
                                    reference.comparisonTotalTokens = snapshot.comparisonTotalTokens
                                    if window.offset != 0 {
                                        Self.copyLastUpdated(from: snapshot, to: &reference)
                                    }
                                }
                                focused += snapshot.selectedSession == nil ? 0 : 1
                                let differences = Self.differences(snapshot, reference)
                                if !differences.isEmpty {
                                    XCTFail("\(name) workItem=\(session ?? "none"): \(differences)")
                                    return
                                }
                            }
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(compared, 1_000)
        XCTAssertGreaterThan(focused, 500)
    }

    private static func copyLastUpdated(
        from source: TokenUsageDashboardSnapshot, to target: inout TokenUsageDashboardSnapshot
    ) {
        target.codexLastUpdated = source.codexLastUpdated
        target.claudeLastUpdated = source.claudeLastUpdated
        target.antigravityLastUpdated = source.antigravityLastUpdated
        target.grokLastUpdated = source.grokLastUpdated
        target.overallLastUpdated = source.overallLastUpdated
        target.codexLastUpdatedString = source.codexLastUpdatedString
        target.claudeLastUpdatedString = source.claudeLastUpdatedString
        target.antigravityLastUpdatedString = source.antigravityLastUpdatedString
        target.grokLastUpdatedString = source.grokLastUpdatedString
        target.overallLastUpdatedString = source.overallLastUpdatedString
    }

    private static func differences(
        _ actual: TokenUsageDashboardSnapshot, _ expected: TokenUsageDashboardSnapshot
    ) -> String {
        zip(Mirror(reflecting: actual).children, Mirror(reflecting: expected).children)
            .filter { "\($0.0.value)" != "\($0.1.value)" }
            // Dictionary descriptions are unordered, so equality decides and this only names fields.
            .compactMap { actual == expected ? nil : "\($0.0.label ?? "?"): \($0.0.value) != \($0.1.value)" }
            .joined(separator: "\n")
    }

    private static func events(now: Date, calendar: Calendar) -> [TokenUsageEvent] {
        let midnight = calendar.startOfDay(for: now)
        let newYear = calendar.date(from: DateComponents(year: 2027, month: 1, day: 1)) ?? now
        // Both sides of the new year and of midnight, then steps that reach back two years.
        var dates = [-3_600.0, -1, 0, 1, 3_600].map { newYear.addingTimeInterval($0) }
        dates += [-1.0, 1].map { midnight.addingTimeInterval($0) }
        dates += (0..<240).map { now.addingTimeInterval(-TimeInterval($0 * $0 * 1_100 + $0 * 7)) }
        let tools: [TokenUsageAITool] = [.codex, .claude, .antigravity]
        let projects = ["project_a", "project_a", "project_b", "project_global"]
        let tasks: [TokenUsageTaskType] = [.testing, .debugging, .uncategorized]
        let stages: [TokenUsageStage] = [.verify, .summarize]
        return dates.enumerated().map { index, date in
            let input = 100 + index
            let cached = index % 4 == 0 ? 0 : 60
            return TokenUsageEvent(
                schemaVersion: 1, deviceID: "device_fixture", projectID: projects[(index / 2) % projects.count],
                artifactID: "artifact_fixture", runID: "run_drill_\(index % 11)", spanID: "span_drill_\(index)",
                aiTool: tools[(index / 3) % tools.count], taskType: tasks[(index / 5) % tasks.count],
                stage: stages[(index / 7) % stages.count], model: index % 9 == 0 ? "unknown" : "model_\(index % 3)",
                inputTokens: input, outputTokens: 50, totalTokens: input + 50,
                tokenBreakdown: TokenUsageBreakdown(
                    system: 10, user: 20, history: 0, repoContext: 0, toolOutput: 0,
                    generatedOutput: 50, unknown: input - 30
                ),
                tokenAccounting: index % 6 == 0 ? nil : TokenUsageAccounting(
                    uncachedInputTokens: input - cached, cacheCreationInputTokens: 0,
                    cacheReadInputTokens: cached, reasoningOutputTokens: 0
                ),
                latencyMS: 10, createdAt: ISO8601DateFormatter.tokenUsage.string(from: date)
            )
        }
    }
}
