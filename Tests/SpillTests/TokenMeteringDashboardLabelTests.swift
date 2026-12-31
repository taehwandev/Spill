import AppKit
import SwiftUI
import XCTest
@testable import Spill

/// Names on the dashboard that must not repeat or collide, plus an opt-in render
/// of the dashboard and limit popover (`SPILL_DASHBOARD_PREVIEW_DIR`) that uses
/// synthetic data and an isolated `UserDefaults` suite.
@MainActor
final class TokenMeteringDashboardLabelTests: XCTestCase {
    func testLimitsSharingAWindowNameAreToldApartByTheirOwnLabels() throws {
        let strip = TokenMeteringDashboardLimitsPresentation(
            snapshots: [
                limit(.claude, "week_all", "Weekly", used: 84),
                limit(.claude, "model_opus", "Opus Weekly", used: 40)
            ],
            tools: [.claude],
            language: .korean
        )
        let group = try XCTUnwrap(strip.toolGroups.first)
        let names = group.gauges.map { strip.limitName(for: $0, in: group) }

        XCTAssertEqual(Set(names), ["주간", "Opus 주간"])
        XCTAssertTrue(strip.accessibilityText(for: group).contains("Opus 주간 60% 남음"))
        XCTAssertEqual(
            Set(group.snapshots.map { strip.detailTitle(for: $0, in: group) }),
            ["주간 16%", "Opus 주간 60%"]
        )
    }

    func testLimitsWithNothingToTellThemApartKeepTheSharedName() throws {
        let strip = TokenMeteringDashboardLimitsPresentation(
            snapshots: [
                limit(.codex, "codex:primary", "Weekly", used: 10),
                limit(.codex, "codex:secondary", "Weekly", used: 20)
            ],
            tools: [.codex],
            language: .english
        )
        let group = try XCTUnwrap(strip.toolGroups.first)
        let weekly = strip.columnTitle(for: group.snapshots[0])

        XCTAssertEqual(group.gauges.map { strip.limitName(for: $0, in: group) }, [weekly, weekly])
    }

    func testModelScopedNameIsNotRepeated() throws {
        let strip = TokenMeteringDashboardLimitsPresentation(
            snapshots: [
                limit(.claude, "week_all", "Weekly", used: 21),
                limit(.claude, "weekly_scoped_fable", "Fable", used: 0)
            ],
            tools: [.claude],
            language: .korean
        )
        let group = try XCTUnwrap(strip.toolGroups.first)

        XCTAssertEqual(group.gauges.map { strip.limitName(for: $0, in: group) }, ["주간", "Fable 주간"])
    }

    func testTrendHeaderSpellsTheBucketDateOnce() {
        let bucket = TokenUsageDashboardTrendBucket(
            id: "2026-12-31", title: "12/31", detail: "Dec 31 · 438K", value: "438K",
            eventCount: 3, totalTokens: 438_000, ratio: 1, hasEvents: true, toolRows: []
        )
        for language in TokenMeteringLanguage.allCases {
            let text = TokenMeteringDashboardTrendSection.headerDetail(for: bucket, language: language)
            XCTAssertTrue(text.hasPrefix("Dec 31 · 438K · "))
            XCTAssertFalse(text.contains("12/31"))
        }
    }

    func testRenderDashboardPreviewWhenRequested() async throws {
        guard let outputPath = ProcessInfo.processInfo.environment["SPILL_DASHBOARD_PREVIEW_DIR"] else {
            throw XCTSkip("Set SPILL_DASHBOARD_PREVIEW_DIR to render visual preview images")
        }
        let output = URL(fileURLWithPath: outputPath)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("DashboardPreview-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let suiteName = "dev.spill.tests.dashboard-preview.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: scratch)
        }
        _ = NSApplication.shared

        let usageStore = TokenUsageStore(fileURL: scratch.appendingPathComponent("events.json"))
        try usageStore.replaceEvents(previewEvents())
        let limits = previewLimits()
        let settings = SpillSettings(defaults: defaults)
        let languages: [(String, SpillAppLanguage, TokenMeteringLanguage)] = [
            ("ko", .korean, .korean), ("en", .english, .english), ("ja", .japanese, .japanese)
        ]

        for (code, appLanguage, language) in languages {
            settings.appLanguage = appLanguage
            let center = NotificationCenter()
            let store = TokenUsageDashboardStore(
                usageStore: usageStore, loadsInitialPanelSummary: false,
                notificationCenter: center, distributedNotificationCenter: center
            )
            store.setLanguage(language)
            store.refresh(trackLiveUpdates: false)
            store.setSelectedPeriod(.sevenDays)
            let view = TokenMeteringDashboardView(
                store: store,
                cloudServiceStatusStore: CloudServiceStatusStore(
                    cacheURL: scratch.appendingPathComponent("status.json"), remoteRefreshRequest: { _ in }
                ),
                settings: settings,
                limitStore: TokenUsageDashboardLimitStore(read: { limits }),
                setupActionStore: TokenMeteringSetupActionStore(installationReader: { _ in true }),
                syncsVisibleAITools: false
            )
            try await render(
                view, size: TokenMeteringDashboardWindowMetrics.minimumContentSize,
                to: output.appendingPathComponent("\(code)-min-dark.png")
            )

            let presentation = TokenMeteringDashboardLimitsPresentation(
                snapshots: limits, tools: [.claude], language: language
            )
            let group = try XCTUnwrap(presentation.toolGroups.first { $0.tool == .claude })
            try await render(
                TokenMeteringDashboardLimitDetailPopover(group: group, presentation: presentation)
                    .background(Color(nsColor: .windowBackgroundColor)),
                size: CGSize(width: 240, height: 220),
                to: output.appendingPathComponent("\(code)-popover-limits.png")
            )
        }
    }

    private func render<V: View>(_ view: V, size: CGSize, to url: URL) async throws {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
            backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .dark))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: size)
        window.contentView = host
        defer { window.close() }
        for _ in 0..<60 {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let data = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try data.write(to: url, options: .atomic)
    }

    private func limit(
        _ tool: TokenUsageAITool, _ key: String, _ label: String, used: Double,
        minutes: Int = 10_080, resetsIn: TimeInterval = 3 * 86_400
    ) -> TokenUsageLimitSnapshot {
        TokenUsageLimitSnapshot(
            aiTool: tool, limitKey: key, label: label, usedPercent: used, remainingCredits: nil,
            windowMinutes: minutes, resetsAt: Date().addingTimeInterval(resetsIn),
            capturedAt: Date(), source: .serverExact
        )
    }

    /// Claude carries the widest names: a general week beside a model-scoped
    /// week whose key does not mark it as scoped.
    private func previewLimits() -> [TokenUsageLimitSnapshot] {
        [
            limit(.claude, "session_5h", "5-hour", used: 97, minutes: 300, resetsIn: 3_600),
            limit(.claude, "week_all", "Weekly", used: 84),
            limit(.claude, "model_opus", "Opus Weekly", used: 40),
            limit(.codex, "codex:primary", "Weekly", used: 19),
            limit(.codex, "spark:primary", "GPT-5.3-Codex-Spark", used: 8),
            limit(.antigravity, "agy_quota:gemini:5h", "Gemini 5-hour", used: 50, minutes: 300, resetsIn: 3_600)
        ]
    }

    private func previewEvents() -> [TokenUsageEvent] {
        let tools: [TokenUsageAITool] = [.codex, .claude, .antigravity]
        return (0..<21).map { index in
            let input = 120_000 + (index % 7) * 9_000
            return TokenUsageEvent(
                schemaVersion: 1, deviceID: "device_synthetic", projectID: "project_synthetic",
                artifactID: "artifact_synthetic", runID: "run_\(index)_synthetic", spanID: "span_\(index)",
                aiTool: tools[index % 3], taskType: .debugging, stage: .verify, model: "synthetic-model",
                inputTokens: input, outputTokens: 0, totalTokens: input,
                tokenBreakdown: TokenUsageBreakdown(
                    system: 0, user: 0, history: 0, repoContext: 0, toolOutput: 0, generatedOutput: 0,
                    unknown: input
                ),
                latencyMS: 0,
                createdAt: ISO8601DateFormatter.tokenUsage.string(
                    from: Date().addingTimeInterval(-Double(index % 7) * 86_400 - 60)
                )
            )
        }
    }
}
