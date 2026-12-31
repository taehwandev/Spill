import XCTest
@testable import Spill

@MainActor
final class TokenMeteringDashboardSidebarLayoutTests: XCTestCase {
    func testHeadlineNamesTheSelectedWorkItemToolFolderAndPeriod() {
        func title(session: String? = nil, tool: TokenUsageAITool? = nil, folder: String? = nil) -> String {
            TokenMeteringDashboardHeadline.title(
                sessionTitle: session,
                tool: tool,
                folderTitle: folder,
                periodText: "7 days",
                language: .english
            )
        }
        let allTools = TokenMeteringL10n.text(.allToolsCombined, language: .english)
        let selected = TokenMeteringL10n.text(.selectedWorkItemHeader, language: .english)

        XCTAssertEqual(title(), "\(allTools) · 7 days")
        XCTAssertEqual(title(folder: "Folder abcd"), "\(allTools) · Folder abcd · 7 days")
        XCTAssertEqual(title(tool: .codex), "\(TokenUsageAITool.codex.dashboardLabel(language: .english)) · 7 days")
        XCTAssertEqual(title(session: "Code review", tool: .codex), "\(selected) · Code review · 7 days")
    }

    func testHeadlinePeriodNamesThePickedDayBeforeThePeriod() {
        XCTAssertEqual(
            TokenMeteringDashboardHeadline.periodText(
                period: .sevenDays,
                offset: 0,
                selectedDayTitle: "Dec 31",
                language: .english
            ),
            "Dec 31"
        )
    }

    func testSidebarCopyExistsInAllLanguages() {
        let keys: [TokenMeteringTextKey] = [
            .dashboardToolsSection, .allToolsCombined, .topModel, .labelCoverageShort, .breakdownTitle,
            .breakdownTabModels, .breakdownTabTasks, .breakdownTabStages, .breakdownTabAccounting,
            .agentDiagnostics, .agentIdle, .setupBadgeConfigured, .setupBadgeNeeded, .previousPeriod,
            .nextPeriod, .localActivityIdle
        ]
        for key in keys {
            for language in TokenMeteringLanguage.allCases {
                XCTAssertNotEqual(TokenMeteringL10n.text(key, language: language), "token_metering.\(key)")
                XCTAssertFalse(TokenMeteringL10n.text(key, language: language).isEmpty)
            }
        }
        XCTAssertEqual(TokenMeteringL10n.text(.topModel, language: .korean), "가장 많이 쓴 모델")
    }

    func testTrendAxisLabelsThinOutAndKeepTheHighlightedBar() {
        let all = TokenMeteringDashboardTrendChart.labeledIndices(count: 7, slotWidth: 80, highlighted: nil)
        XCTAssertEqual(all, Set(0..<7))

        let thinned = TokenMeteringDashboardTrendChart.labeledIndices(count: 30, slotWidth: 12, highlighted: 10)
        XCTAssertTrue(thinned.contains(10))
        let sorted = thinned.sorted()
        XCTAssertTrue(zip(sorted, sorted.dropFirst()).allSatisfy { $1 - $0 >= 3 })
    }

    func testDashboardTextStaysAtOrAboveTenPoints() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Sources/Spill/TokenMetering/Dashboard")
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let source = try String(contentsOf: url, encoding: .utf8)
            XCTAssertNil(
                source.range(of: #"\.system\(size: [0-9](\.[0-9]+)?[,)]"#, options: .regularExpression),
                url.lastPathComponent
            )
        }
    }

    func testSelectingAWorkItemKeepsTheAllToolsTotal() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SidebarTotal-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let usageStore = TokenUsageStore(fileURL: directory.appendingPathComponent("events.json"))
        try usageStore.replaceEvents([event("first", tool: .codex, input: 700), event("second", tool: .claude, input: 300)])
        let center = NotificationCenter()
        let store = TokenUsageDashboardStore(
            usageStore: usageStore,
            loadsInitialPanelSummary: false,
            notificationCenter: center,
            distributedNotificationCenter: center
        )
        store.refresh(trackLiveUpdates: false)
        let allBefore = try XCTUnwrap(store.snapshot.toolFilters.first(where: { $0.tool == nil }))
        let session = try XCTUnwrap(store.snapshot.sessions.first)

        store.selectSession(session.id)
        for _ in 0..<200 where store.snapshot.selectedSession == nil {
            try await Task.sleep(nanoseconds: 20_000_000)
        }

        XCTAssertNotNil(store.snapshot.selectedSession)
        let allAfter = try XCTUnwrap(store.snapshot.toolFilters.first(where: { $0.tool == nil }))
        XCTAssertEqual(allAfter.tokenValue, allBefore.tokenValue)
        XCTAssertEqual(allAfter.eventCount, 2)
        XCTAssertLessThan(store.snapshot.totalTokens, 1_000)
    }

    private func event(_ id: String, tool: TokenUsageAITool, input: Int) -> TokenUsageEvent {
        TokenUsageEvent(
            schemaVersion: 1, deviceID: "device_synthetic", projectID: "project_synthetic",
            artifactID: "artifact_synthetic", runID: "run_\(id)_synthetic", spanID: "span_\(id)",
            aiTool: tool, taskType: tool == .codex ? .codeReview : .debugging, stage: .verify, model: "synthetic-model",
            inputTokens: input, outputTokens: 0, totalTokens: input,
            tokenBreakdown: TokenUsageBreakdown(
                system: 0, user: 0, history: 0, repoContext: 0, toolOutput: 0, generatedOutput: 0, unknown: input
            ),
            latencyMS: 0, createdAt: ISO8601DateFormatter.tokenUsage.string(from: Date())
        )
    }
}
