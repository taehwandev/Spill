import Combine
import Foundation
import XCTest
@testable import Spill

/// Temporary stores only: screen scope, delete scope and selection changes.
@MainActor
final class TokenUsageDashboardSelectionTests: XCTestCase {
    private var directories: [URL] = []

    override func tearDown() async throws {
        directories.forEach { try? FileManager.default.removeItem(at: $0) }
        directories = []
    }

    func testAllHasNoBoundsWhileNavigatedYearsStayCalendarYears() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Seoul"))
        func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) throws -> Date {
            try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour)))
        }
        for now in [try date(2026, 12, 31, 23), try date(2027, 1, 1)] {
            let all = TokenUsageDashboardSnapshot.cutoffDateRange(
                for: .all, periodOffset: 0, now: now, calendar: calendar
            )
            XCTAssertNil(all.start)
            XCTAssertNil(all.end)
        }
        let previous = TokenUsageDashboardSnapshot.cutoffDateRange(
            for: .all, periodOffset: -1, now: try date(2027, 1, 1), calendar: calendar
        )
        XCTAssertEqual(previous.start, try date(2026, 1, 1))
        XCTAssertEqual(previous.end, try date(2027, 1, 1))
    }

    func testStreamedWorkItemsMatchTheEventPathAcrossYearsRunsAndMidnight() throws {
        let usageStore = makeStore()
        let calendar = localCalendar()
        let now = Date()
        var events: [TokenUsageEvent] = []
        for index in 0..<400 {
            // Steps of 53 minutes cross local midnights; every fifth record is over a year old.
            let age = TimeInterval(index * 53 * 60 + (index % 5 == 0 ? 400 * 86_400 : 0))
            events.append(Self.event(
                "span_stream_\(index)",
                date: now.addingTimeInterval(-age),
                tool: index % 3 == 0 ? .claude : .codex,
                project: "project_\(index % 4)",
                run: "run_stream_\(index % 37)",
                task: index % 2 == 0 ? .testing : .debugging,
                tokens: 100 + index
            ))
        }
        try usageStore.replaceEvents(events)

        for tool in [nil, TokenUsageAITool.codex] {
            let sql = try XCTUnwrap(TokenUsageDashboardSnapshot.buildFromSQLAggregates(
                usageStore: usageStore, selectedTool: tool, selectedPeriod: .all,
                language: .english, now: now, calendar: calendar
            ))
            let expected = TokenUsageDashboardSnapshot(
                events: usageStore.loadEvents(), selectedTool: tool, selectedPeriod: .all,
                language: .english, now: now, calendar: calendar
            )
            XCTAssertEqual(sql.eventCount, tool == nil ? 400 : expected.eventCount)
            XCTAssertEqual(sql.totalTokens, expected.totalTokens)
            XCTAssertEqual(sql.sessions, expected.sessions)
            XCTAssertEqual(sql.projectFilters, expected.projectFilters)
            XCTAssertEqual(sql.toolFilters, expected.toolFilters)
            XCTAssertEqual(sql.taskRows, expected.taskRows)
            XCTAssertEqual(sql.trendBuckets, expected.trendBuckets)
        }
    }

    func testDeletePreviewScreenAndDeletedRecordsAgreeAcrossTheYearBoundary() async throws {
        let calendar = localCalendar()
        let year = calendar.component(.year, from: Date())
        let newYear = try XCTUnwrap(calendar.date(from: DateComponents(year: year, month: 1, day: 1)))
        let lastYearEve = newYear.addingTimeInterval(-1)
        let firstSecond = newYear.addingTimeInterval(1)
        let older = newYear.addingTimeInterval(-500 * 86_400)
        var events: [TokenUsageEvent] = []
        for (dateIndex, date) in [older, lastYearEve, firstSecond].enumerated() {
            for (toolIndex, tool) in [TokenUsageAITool.codex, .claude].enumerated() {
                for project in ["project_a", "project_b"] {
                    events.append(Self.event(
                        "span_\(dateIndex)_\(toolIndex)_\(project)", date: date, tool: tool, project: project
                    ))
                }
            }
        }
        let lastYearEveID = TokenUsageDashboardSnapshot.dayID(for: lastYearEve, calendar: calendar)
        let workItemID = TokenUsageDashboardSnapshot.workItemID(for: events[4], calendar: calendar)

        struct Case {
            let name: String
            var tool: TokenUsageAITool?
            var period: TokenUsageDashboardPeriod = .all
            var offset = 0
            var day: String?
            var project: String?
            var session: String?
            let expected: Int
        }
        let cases = [
            Case(name: "all history", expected: 12),
            Case(name: "tool", tool: .claude, expected: 6),
            Case(name: "folder", project: "project_a", expected: 6),
            Case(name: "tool and folder", tool: .codex, project: "project_b", expected: 3),
            Case(name: "work item", session: workItemID, expected: 2),
            Case(name: "tool and work item", tool: .codex, session: workItemID, expected: 1),
            Case(name: "date", day: lastYearEveID, expected: 4),
            Case(name: "date, tool, folder", tool: .claude, day: lastYearEveID, project: "project_a", expected: 1),
            Case(name: "previous year", offset: -1, expected: older >= calendar.date(byAdding: .year, value: -1, to: newYear)! ? 8 : 4)
        ]

        for item in cases {
            let usageStore = makeStore()
            try usageStore.replaceEvents(events)
            let store = makeDashboard(usageStore)
            store.restoreFilters(DashboardRestoredFilters(
                tool: item.tool?.rawValue, period: item.period.rawValue, offset: item.offset,
                day: item.day, project: item.project, session: item.session, month: nil
            ))
            store.refreshAsync(trackLiveUpdates: false)
            try await waitUntilLoaded(store)
            XCTAssertEqual(store.snapshot.eventCount, item.expected, item.name)

            let preview = store.clearPreview(for: .currentScope)
            XCTAssertEqual(preview.eventCount, item.expected, item.name)
            XCTAssertEqual(preview.totalTokens, store.snapshot.totalTokens, item.name)

            store.clearEvents(preview)
            let remaining = Set(usageStore.loadEvents().map(\.spanID))
            XCTAssertEqual(remaining.count, events.count - item.expected, item.name)
            XCTAssertTrue(remaining.isDisjoint(with: preview.spanIDs), item.name)
        }
    }

    func testPeriodAllDeleteCoversEveryYearAndKeepsHiddenTools() async throws {
        let usageStore = makeStore()
        let older = Date().addingTimeInterval(-800 * 86_400)
        try usageStore.replaceEvents([
            Self.event("span_old_codex", date: older, tool: .codex),
            Self.event("span_new_codex", date: Date(), tool: .codex),
            Self.event("span_old_claude", date: older, tool: .claude)
        ])
        let store = makeDashboard(usageStore)
        store.setVisibleAITools([.codex])
        store.setSelectedPeriod(.all)
        try await waitUntilLoaded(store)

        let preview = store.clearPreview(for: .period(.all))
        XCTAssertEqual(preview.eventCount, 2)
        XCTAssertEqual(preview.eventCount, store.snapshot.eventCount)
        store.clearEvents(preview)
        XCTAssertEqual(usageStore.loadEvents().map(\.spanID), ["span_old_claude"])
    }

    func testChangedSelectionHidesOldNumbersAndRevisitUsesCache() async throws {
        let usageStore = makeStore()
        try usageStore.replaceEvents([
            Self.event("span_today", date: Date(), project: "project_a"),
            Self.event("span_old", date: Date().addingTimeInterval(-90 * 86_400), project: "project_b")
        ])
        let store = makeDashboard(usageStore)
        store.refreshAsync(trackLiveUpdates: false)
        try await waitUntilLoaded(store)
        XCTAssertFalse(store.isAwaitingSelection)
        XCTAssertEqual(store.snapshot.eventCount, 1)

        store.setSelectedPeriod(.all)
        XCTAssertTrue(store.isAwaitingSelection)
        try await waitUntilLoaded(store)
        XCTAssertFalse(store.isAwaitingSelection)
        XCTAssertEqual(store.snapshot.eventCount, 2)

        // Back to a selection already built: its numbers are there before the refresh ends.
        store.setSelectedPeriod(.today)
        XCTAssertFalse(store.isAwaitingSelection)
        XCTAssertEqual(store.snapshot.eventCount, 1)
        try await waitUntilLoaded(store)

        // Same selection, automatic refresh: nothing is hidden.
        store.refreshAsync()
        XCTAssertFalse(store.isAwaitingSelection)
        try await waitUntilLoaded(store)

        store.setSelectedPeriod(.all)
        XCTAssertFalse(store.isAwaitingSelection)
        XCTAssertEqual(store.snapshot.eventCount, 2)
        try await waitUntilLoaded(store)

        store.setSelectedProjectID("project_b")
        XCTAssertTrue(store.isAwaitingSelection)
        XCTAssertTrue(store.keepsFolderFilters)
        try await waitUntilLoaded(store)
        XCTAssertFalse(store.isAwaitingSelection)
        XCTAssertEqual(store.snapshot.eventCount, 1)
    }

    func testFolderAndWorkItemSelectionsNarrowAndRestoreTheView() async throws {
        let usageStore = makeStore()
        try usageStore.replaceEvents([
            Self.event("span_first", date: Date(), project: "project_a", tokens: 100),
            Self.event("span_second", date: Date(), project: "project_a", task: .debugging, tokens: 200),
            Self.event("span_other", date: Date(), project: "project_b", tokens: 400)
        ])
        let store = makeDashboard(usageStore)
        store.setSelectedPeriod(.all)
        try await waitUntilLoaded(store)

        store.setSelectedProjectID("project_a")
        try await waitUntilLoaded(store)
        XCTAssertEqual(store.snapshot.totalTokens, 300)
        XCTAssertEqual(store.unfilteredSnapshot.eventCount, 3)
        XCTAssertTrue(store.unfilteredSnapshot.sessions.isEmpty)

        let folderView = store.snapshot
        let workItem = try XCTUnwrap(folderView.sessions.first { $0.value == "200" })
        store.selectSession(workItem.id)
        try await waitUntilLoaded(store)
        XCTAssertEqual(store.snapshot.totalTokens, 200)
        XCTAssertEqual(store.snapshot.selectedSession, workItem)
        XCTAssertEqual(store.snapshot.sessions, folderView.sessions)

        // Clearing shows the folder again at once.
        store.clearWorkItemSelection()
        XCTAssertFalse(store.isDashboardRefreshInProgress)
        XCTAssertEqual(store.snapshot, folderView)

        // New records invalidate what the focus was narrowed from.
        store.selectSession(workItem.id)
        try await waitUntilLoaded(store)
        try usageStore.replaceEvents(usageStore.loadEvents() + [
            Self.event("span_third", date: Date(), project: "project_a", task: .debugging, tokens: 50)
        ])
        store.clearWorkItemSelection()
        try await waitUntilLoaded(store)
        XCTAssertEqual(store.snapshot.totalTokens, 350)
        XCTAssertNil(store.snapshot.selectedSession)
    }

    func testClearingAWorkItemAfterNewRecordsShowsTheSameViewAtOnce() async throws {
        let usageStore = makeStore()
        try usageStore.replaceEvents([
            Self.event("span_first", date: Date(), tokens: 100),
            Self.event("span_second", date: Date(), task: .debugging, tokens: 200)
        ])
        let store = makeDashboard(usageStore)
        store.setSelectedPeriod(.all)
        try await waitUntilLoaded(store)
        let unfocused = store.snapshot
        store.selectSession(try XCTUnwrap(unfocused.sessions.first).id)
        try await waitUntilLoaded(store)
        try usageStore.replaceEvents(usageStore.loadEvents() + [
            Self.event("span_third", date: Date(), task: .debugging, tokens: 50)
        ])

        // No build can read while the store is locked, so this is what shows without one.
        holdBuilds(usageStore)
        store.clearWorkItemSelection()
        let shownAtOnce = store.snapshot
        let isCatchingUp = store.isDashboardRefreshInProgress
        releaseBuilds(usageStore)

        XCTAssertEqual(shownAtOnce, unfocused)
        XCTAssertTrue(isCatchingUp)
        try await waitUntilLoaded(store)
        XCTAssertEqual(store.snapshot.totalTokens, 350)
        XCTAssertNil(store.snapshot.selectedSession)
    }

    func testRecordsArrivingAfterAClearDoNotRestartItsRefresh() async throws {
        let usageStore = makeStore()
        try usageStore.replaceEvents([Self.event("span_first", date: Date())])
        let notifications = NotificationCenter()
        let store = TokenUsageDashboardStore(
            usageStore: usageStore, loadsInitialPanelSummary: false,
            notificationCenter: notifications, distributedNotificationCenter: NotificationCenter()
        )
        store.setSelectedPeriod(.all)
        try await waitUntilLoaded(store)
        store.selectSession(try XCTUnwrap(store.snapshot.sessions.first).id)
        try await waitUntilLoaded(store)
        usageStore.noteDataChanged()

        var finishedRefreshes = 0
        let observation = store.$isRefreshing.dropFirst().sink { finishedRefreshes += $0 ? 0 : 1 }
        defer { observation.cancel() }
        holdBuilds(usageStore)
        store.clearWorkItemSelection()
        notifications.post(name: TokenUsageStore.eventsDidChangeNotification, object: usageStore)
        // Longer than the notification debounce, with the first build still unable to finish.
        try? await Task.sleep(nanoseconds: 600_000_000)
        releaseBuilds(usageStore)

        // The clear's own refresh is published, then the one the new records asked for.
        let deadline = ProcessInfo.processInfo.systemUptime + 10
        while finishedRefreshes < 2, ProcessInfo.processInfo.systemUptime < deadline {
            try await Task.sleep(nanoseconds: 5_000_000)
        }
        XCTAssertEqual(finishedRefreshes, 2)
    }

    func testRapidSelectionChangesEndOnTheLastSelection() async throws {
        let fixture = try TokenUsageDashboardLargeFixture(eventCount: 20_000)
        defer { fixture.remove() }
        let store = makeDashboard(fixture.usageStore)
        store.refreshAsync(trackLiveUpdates: false)
        try await waitUntilLoaded(store)

        store.setSelectedPeriod(.all)
        store.setSelectedTool(.claude)
        store.setSelectedPeriod(.sevenDays)
        store.setSelectedPeriod(.all)
        store.setSelectedTool(.codex)
        XCTAssertTrue(store.isAwaitingSelection)
        var mismatched = false
        while store.isDashboardRefreshInProgress {
            mismatched = mismatched || (!store.isAwaitingSelection && store.snapshot.eventCount != 10_000)
            try await Task.sleep(nanoseconds: 2_000_000)
        }
        XCTAssertFalse(mismatched)
        XCTAssertFalse(store.isAwaitingSelection)
        XCTAssertEqual(store.snapshot.eventCount, 10_000)
        XCTAssertEqual(store.appliedSelectionScope, store.selectionScope)
    }

    /// Synchronous wrappers: a held store lock keeps every background build from reading.
    private func holdBuilds(_ usageStore: TokenUsageStore) { usageStore.lock.lock() }
    private func releaseBuilds(_ usageStore: TokenUsageStore) { usageStore.lock.unlock() }

    private func makeStore() -> TokenUsageStore {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("DashboardSelection-\(UUID().uuidString)", isDirectory: true)
        directories.append(directory)
        return TokenUsageStore(fileURL: directory.appendingPathComponent("events.json"))
    }

    private func makeDashboard(_ usageStore: TokenUsageStore) -> TokenUsageDashboardStore {
        TokenUsageDashboardStore(
            usageStore: usageStore, loadsInitialPanelSummary: false,
            notificationCenter: NotificationCenter(), distributedNotificationCenter: NotificationCenter()
        )
    }

    private func localCalendar() -> Calendar {
        var calendar = Calendar.autoupdatingCurrent
        calendar.firstWeekday = 1
        return calendar
    }

    private func waitUntilLoaded(_ store: TokenUsageDashboardStore) async throws {
        let deadline = ProcessInfo.processInfo.systemUptime + 30
        while store.isDashboardRefreshInProgress || store.loadState != .loaded {
            guard ProcessInfo.processInfo.systemUptime < deadline else {
                XCTFail("Dashboard refresh did not finish")
                return
            }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    private static func event(
        _ spanID: String,
        date: Date,
        tool: TokenUsageAITool = .codex,
        project: String = "project_a",
        run: String = "run_selection",
        task: TokenUsageTaskType = .testing,
        tokens: Int = 150
    ) -> TokenUsageEvent {
        TokenUsageEvent(
            schemaVersion: 1, deviceID: "device_fixture", projectID: project,
            artifactID: "artifact_fixture", runID: run, spanID: spanID,
            aiTool: tool, taskType: task, stage: .verify, model: "fixture-model",
            inputTokens: tokens - 50, outputTokens: 50, totalTokens: tokens,
            tokenBreakdown: TokenUsageBreakdown(
                system: 0, user: 0, history: 0, repoContext: 0, toolOutput: 0,
                generatedOutput: 0, unknown: tokens
            ),
            tokenAccounting: nil, latencyMS: 10,
            createdAt: ISO8601DateFormatter.tokenUsage.string(from: date)
        )
    }
}
