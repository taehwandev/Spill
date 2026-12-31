import Foundation
import SQLite3
import XCTest
@testable import Spill

@MainActor
final class TokenUsageSummaryRefreshTests: XCTestCase {
    func testMenuReadsOnlyForNewDayRevisionToolsOrScope() async throws {
        let fixture = try TokenUsageDashboardLargeFixture(eventCount: 10)
        defer { fixture.remove() }
        let suite = "spill.summary.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SpillSettings(defaults: defaults)
        settings.enabledMenuBarStatusItems = [.ai]
        settings.tokenUsageInputScope = .includeCache
        settings.hiddenTokenUsageAITools = []
        let owner = TokenMeteringCoordinator(
            settings: settings, cloudServiceStatusStore: CloudServiceStatusStore(),
            aiStatusStore: AIStatusStore(statuses: []), usageStore: fixture.usageStore
        )
        let yesterday = try XCTUnwrap(fixture.calendar.date(byAdding: .day, value: -1, to: fixture.now))
        await owner.refreshMenuBarTokenTotalAsync(now: yesterday, force: true)
        XCTAssertEqual(owner.menuBarTokenTotal, 8_000)
        let repeated = await owner.refreshMenuBarTokenTotalAsync(now: yesterday, force: true)
        XCTAssertFalse(repeated)
        settings.tokenUsageInputScope = .freshOnly
        await owner.refreshMenuBarTokenTotalAsync(now: yesterday, force: true)
        XCTAssertEqual(owner.menuBarTokenTotal, 800)
        settings.hiddenTokenUsageAITools = [.claude]
        await owner.refreshMenuBarTokenTotalAsync(now: yesterday, force: true)
        XCTAssertEqual(owner.menuBarTokenTotal, 400)
        await owner.refreshMenuBarTokenTotalAsync(now: fixture.now)
        XCTAssertEqual(owner.menuBarTokenTotal, 0)
        XCTAssertEqual(owner.menuBarAllTimeTokenTotal, 500)
        fixture.usageStore.noteDataChanged()
        let refreshed = await owner.refreshMenuBarTokenTotalAsync(now: fixture.now, force: true)
        XCTAssertTrue(refreshed)
    }

    func testClosedPanelDefersChangesUntilOpenAndRefreshesVisibleFilters() async throws {
        let fixture = try TokenUsageDashboardLargeFixture(eventCount: 10)
        defer { fixture.remove() }
        let store = fixture.usageStore
        let center = NotificationCenter()
        let database = try store.openDatabase()
        let date = ISO8601DateFormatter.tokenUsage.string(from: Date())
        let sql = "UPDATE token_usage_events SET created_at='\(date)'"
        XCTAssertEqual(sqlite3_exec(database, sql, nil, nil, nil), SQLITE_OK)
        sqlite3_close(database)
        store.noteDataChanged()
        let panel = TokenUsageDashboardStore(
            usageStore: store, isPanelVisible: false, notificationCenter: center,
            distributedNotificationCenter: NotificationCenter()
        )
        panel.setLanguage(.english)
        panel.setVisibleAITools([.codex])
        center.post(name: TokenUsageStore.eventsDidChangeNotification, object: store)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(panel.panelSummary, .empty)
        panel.setPanelVisible(true)
        try await waitForSummary { panel.panelSummary.eventCount == 5 }
        XCTAssertEqual(panel.panelSummary.exactFreshTotalTokens, 500)
        let english = panel.panelSummary
        panel.setLanguage(.korean)
        try await waitForSummary { panel.panelSummary != english }
        panel.setPanelVisible(false)
        panel.setVisibleAITools([.codex, .claude])
        panel.refreshPanelSummary()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(panel.panelSummary.eventCount, 5)
        panel.setPanelVisible(true)
        try await waitForSummary { panel.panelSummary.eventCount == 10 }
        XCTAssertEqual(panel.panelSummary.totalTokens, 10_000)
    }
}

extension TokenUsageSummaryRefreshTests {
    func testPanelSummaryCountsOnceAndRejectsPartialReads() throws {
        let fixture = try TokenUsageDashboardLargeFixture(eventCount: 10)
        defer { fixture.remove() }
        let store = fixture.usageStore
        let db = try store.openDatabase()
        defer { sqlite3_close(db) }
        let calls = UnsafeMutablePointer<Int>.allocate(capacity: 1)
        calls.initialize(to: 0)
        defer {
            sqlite3_trace_v2(db, 0, nil, nil)
            calls.deinitialize(count: 1)
            calls.deallocate()
        }
        let result = sqlite3_trace_v2(db, UInt32(SQLITE_TRACE_STMT), { _, context, stmt, _ in
            if let sql = sqlite3_sql(OpaquePointer(stmt)), String(cString: sql).contains("COUNT(*)") {
                context?.assumingMemoryBound(to: Int.self).pointee += 1
            }
            return 0
        }, calls)
        XCTAssertEqual(result, SQLITE_OK)
        func read() -> TokenUsageDashboardSummary? {
            store.dashboardSummaryIfAvailable(
                startingAt: fixture.currentMonthStart, endingBefore: fixture.now, database: db
            )
        }
        XCTAssertEqual(read()?.eventCount, 8)
        XCTAssertEqual(calls.pointee, 1)
        XCTAssertEqual(sqlite3_set_authorizer(db, { _, operation, _, column, _, _ in
            if operation == SQLITE_READ, let column, String(cString: column) == "task_type" {
                return SQLITE_DENY
            }
            return SQLITE_OK
        }, nil), SQLITE_OK)
        XCTAssertNil(read())
        sqlite3_set_authorizer(db, nil, nil)
        XCTAssertEqual(read()?.eventCount, 8)
    }

    private func waitForSummary(_ ready: () -> Bool) async throws {
        for _ in 0..<200 {
            if ready() { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("The visible panel did not receive the requested summary")
    }
}
