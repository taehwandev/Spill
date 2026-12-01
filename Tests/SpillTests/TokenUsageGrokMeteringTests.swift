import Foundation
import XCTest
@testable import Spill

/// The ledger fixture is a real Grok Build 1.0.96 `usage.json` (headless run,
/// one turn); headless JSON for the same run reported input_tokens=60396 and
/// cache_read_input_tokens=392448, so `inputTokens` includes cached reads.
final class TokenUsageGrokMeteringTests: XCTestCase {
    private static let sessionID = "01a22f41-b906-7261-9e15-1239e55c311e"

    func testGrokIsADashboardToolWithLocalRuntimeKind() throws {
        XCTAssertTrue(TokenUsageAITool.dashboardTools.contains(.grok))
        XCTAssertEqual(TokenUsageAITool.grok.localAIToolKind, .grok)
        XCTAssertEqual(LocalAIToolKind.grok.tokenUsageDashboardTool, .grok)
        XCTAssertEqual(LocalAIToolKind.grok.executableNames, ["grok"])
        XCTAssertEqual(TokenUsageAITool.grok.dashboardLabel(language: .english), "Grok Build")
        XCTAssertTrue(TokenMeteringAdapterKit.localRuntimeAdapters.contains { $0.aiTool == .grok })
        XCTAssertFalse(TokenMeteringAdapterKit.hookAdapters.contains { $0.aiTool == .grok })
        XCTAssertNil(TokenMeteringAdapterKit.grok.hookConfigTemplate)

        for label in ["grok", "grok-build", "grok-cli"] {
            let decoded = try JSONDecoder().decode(TokenUsageAITool.self, from: Data("\"\(label)\"".utf8))
            XCTAssertEqual(decoded, .grok, label)
        }
    }

    func testRealLedgerTurnParsesExactCountsWithCacheInsideInput() throws {
        let ledger = try XCTUnwrap(TokenUsageGrokImporter.parseLedger(
            data: Data(Self.ledgerJSON(turns: [Self.realTurn]).utf8), fallbackSessionID: "fallback-id"
        ))
        XCTAssertEqual(ledger.sessionID, Self.sessionID)
        XCTAssertEqual(ledger.unsupportedTurns, 0)
        let record = try XCTUnwrap(ledger.records.first)
        XCTAssertEqual(ledger.records.count, 1)
        XCTAssertEqual(record.model, "grok-4.7-build")
        XCTAssertEqual(record.amounts, .init(
            inputTokens: 452_844, outputTokens: 7_925, uncachedInputTokens: 60_396,
            cacheReadInputTokens: 392_448, cacheCreationInputTokens: 0, reasoningOutputTokens: 6_662
        ))
        XCTAssertEqual(record.endedAt.timeIntervalSince1970, 1_796_089_314.989, accuracy: 0.01)

        let event = TokenUsageGrokImporter.event(
            for: record, sessionID: ledger.sessionID, spanID: "span_grok_fixture01",
            label: .init(taskType: .uncategorized, stage: .summarize, projectID: "project_global")
        )
        XCTAssertNoThrow(try event.validate())
        XCTAssertEqual(event.totalTokens, 460_769)
        XCTAssertEqual(event.aiTool, .grok)
    }

    func testUncachedTotalShapeAndTokenlessTurnsAreNotGuessed() throws {
        let uncached = try XCTUnwrap(TokenUsageGrokImporter.usageAmounts([
            "inputTokens": 100, "cachedReadTokens": 400, "outputTokens": 10, "totalTokens": 510,
        ]))
        XCTAssertEqual(uncached.inputTokens, 500)
        XCTAssertEqual(uncached.uncachedInputTokens, 100)
        XCTAssertNil(TokenUsageGrokImporter.usageAmounts(["costUsdTicks": 5, "modelCalls": 1]))
        XCTAssertNil(TokenUsageGrokImporter.usageAmounts(["inputTokens": 0, "outputTokens": 0]))

        let ledger = try XCTUnwrap(TokenUsageGrokImporter.parseLedger(
            data: Data(Self.ledgerJSON(turns: [#"{"turnNumber":1,"costUsdTicks":9}"#]).utf8),
            fallbackSessionID: Self.sessionID
        ))
        XCTAssertEqual(ledger.records, [])
        XCTAssertEqual(ledger.unsupportedTurns, 1)
    }

    func testImporterImportsChangedLedgersOnceAndCorrectsARewrittenTurn() throws {
        let fixture = try makeFixture()
        try fixture.writeLedger(sessionID: Self.sessionID, turns: [Self.realTurn])

        var summary = fixture.importer.importRecentSessions(into: fixture.store)
        XCTAssertEqual(summary.importedEvents, 1)
        XCTAssertEqual(fixture.importer.importRecentSessions(into: fixture.store).importedEvents, 0)

        let corrected = Self.realTurn.replacingOccurrences(of: "7925", with: "8000")
            .replacingOccurrences(of: "460769", with: "460844")
        try fixture.writeLedger(sessionID: Self.sessionID, turns: [corrected, Self.secondTurn])
        summary = fixture.importer.importRecentSessions(into: fixture.store)
        XCTAssertEqual(summary.importedEvents, 2)

        let events = fixture.store.loadEvents().filter { $0.aiTool == .grok }
        XCTAssertEqual(events.count, 2, "the corrected turn keeps its span instead of adding a row")
        XCTAssertEqual(events.map(\.outputTokens).sorted(), [50, 8_000])
        XCTAssertEqual(Set(events.map(\.runID)).count, 1)
        XCTAssertEqual(events.first { $0.outputTokens == 8_000 }?.tokenAccounting?.cacheReadInputTokens, 392_448)
    }

    func testSubagentChildrenAndForkInheritedTurnsAreNotCountedTwice() throws {
        let fixture = try makeFixture()
        let childID = "01a22f41-b906-7261-9e15-1239e55c3999"
        let parent = try fixture.writeLedger(sessionID: Self.sessionID, turns: [Self.realTurn])
        let meta = parent.appendingPathComponent("subagents/explore-1", isDirectory: true)
        try FileManager.default.createDirectory(at: meta, withIntermediateDirectories: true)
        try Data(#"{"sessionId":"\#(childID)","agentType":"explore"}"#.utf8)
            .write(to: meta.appendingPathComponent("meta.json"))
        try fixture.writeLedger(sessionID: childID, turns: [Self.secondTurn])

        let forkID = "01a22f41-b906-7261-9e15-1239e55c3aaa"
        let fork = try fixture.writeLedger(sessionID: forkID, turns: [Self.realTurn, Self.secondTurn])
        try Data(#"{"parent_session_id":"\#(Self.sessionID)","created_at":"2026-12-01T01:45:00Z"}"#.utf8)
            .write(to: fork.appendingPathComponent("summary.json"))

        let summary = fixture.importer.importRecentSessions(into: fixture.store)
        XCTAssertEqual(summary.skippedSubagentSessions, 1)
        XCTAssertEqual(summary.skippedInheritedRecords, 1)
        XCTAssertEqual(summary.importedEvents, 2, "parent turn + the fork's own new turn")
    }

    func testGrokRuntimeLabelsApplyToMatchingTurns() throws {
        let fixture = try makeFixture()
        try Data(
            #"{"ai_tool":"grok","task_type":"feature","stage":"implement","project_id":"project_fixture01","updated_at":"2026-12-01T01:30:00Z","expires_at":"2026-12-01T02:00:00Z"}"#
                .utf8
        ).write(to: fixture.labelURL)
        try fixture.writeLedger(sessionID: Self.sessionID, turns: [Self.realTurn])
        _ = fixture.importer.importRecentSessions(into: fixture.store)
        let event = try XCTUnwrap(fixture.store.loadEvents().first { $0.aiTool == .grok })
        XCTAssertEqual(event.taskType.rawValue, "feature")
        XCTAssertEqual(event.stage.rawValue, "implement")
        XCTAssertEqual(event.projectID, "project_fixture01")
    }

    // MARK: - Fixtures

    private static let realTurn = """
    {"turnNumber":1,"endedAt":"2026-12-01T01:41:54.989579+00:00","inputTokens":452844,"outputTokens":7925,\
    "cachedReadTokens":392448,"cacheCreationTokens":0,"reasoningTokens":6662,"totalTokens":460769,"modelCalls":13,\
    "costUsdTicks":3645660000,"turnCount":1,"primaryModelId":"grok-4.7-build","modelUsage":{"grok-4.7-build":\
    {"inputTokens":452844,"outputTokens":7925,"cachedReadTokens":392448,"cacheCreationTokens":0,"reasoningTokens":6662,\
    "totalTokens":460769,"modelCalls":13,"costUsdTicks":3645660000}}}
    """

    private static let secondTurn = """
    {"turnNumber":2,"endedAt":"2026-12-01T01:50:00.000000+00:00","inputTokens":1000,"outputTokens":50,\
    "cachedReadTokens":600,"cacheCreationTokens":0,"reasoningTokens":10,"totalTokens":1050,"primaryModelId":"grok-4.7-build"}
    """

    private static func ledgerJSON(turns: [String], sessionID: String = sessionID) -> String {
        """
        {"sessionId":"\(sessionID)","updatedAt":"2026-12-01T01:50:00.000000+00:00",\
        "session":{"inputTokens":1,"outputTokens":1,"primaryModelId":"grok-4.7-build"},"turns":[\(turns.joined(separator: ","))]}
        """
    }

    private struct Fixture {
        let root: URL
        let store: TokenUsageStore
        let importer: TokenUsageGrokImporter
        let labelURL: URL

        @discardableResult
        func writeLedger(sessionID: String, turns: [String]) throws -> URL {
            let directory = root.appendingPathComponent("sessions/%2Ffixture%2Fproject/\(sessionID)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent("usage.json")
            let previous = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            try Data(TokenUsageGrokMeteringTests.ledgerJSON(turns: turns, sessionID: sessionID).utf8).write(to: url)
            // Same-second rewrites must still look changed.
            let modified = max(Date(), (previous ?? .distantPast).addingTimeInterval(1))
            try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
            return directory
        }
    }

    private func makeFixture() throws -> Fixture {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let labelURL = root.appendingPathComponent("grok-timeline.jsonl")
        return Fixture(
            root: root,
            store: TokenUsageStore(fileURL: root.appendingPathComponent("events.json")),
            importer: TokenUsageGrokImporter(
                sessionsDirectoryURL: root.appendingPathComponent("sessions", isDirectory: true),
                stateURL: root.appendingPathComponent("state/grok-state.json"),
                labelTimelineURL: labelURL
            ),
            labelURL: labelURL
        )
    }
}
