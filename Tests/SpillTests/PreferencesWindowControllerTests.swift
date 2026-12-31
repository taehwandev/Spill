import AppKit
import SwiftUI
import XCTest
@testable import Spill

final class PreferencesWindowControllerTests: XCTestCase {
    func testStandaloneSpillGlanceSurfaceIsRemoved() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let preferencesView = try source(
            at: "Sources/Spill/Preferences/PreferencesView.swift",
            root: root
        )
        let sidebarView = try source(
            at: "Sources/Spill/Preferences/Components/PreferencesSidebarView.swift",
            root: root
        )
        let appDelegate = try source(at: "Sources/Spill/App/AppDelegate.swift", root: root)
        let settings = try source(at: "Sources/Spill/Settings/SpillSettings.swift", root: root)
        let dashboardView = try source(
            at: "Sources/Spill/TokenMetering/Dashboard/Screen/TokenMeteringDashboardView.swift",
            root: root
        )
        let dashboardProcess = try source(
            at: "Sources/Spill/TokenMetering/Dashboard/App/TokenMeteringDashboardProcess.swift",
            root: root
        )
        let dashboardStore = try source(
            at: "Sources/Spill/TokenMetering/Dashboard/State/TokenUsageDashboardStore.swift",
            root: root
        )

        XCTAssertFalse(sidebarView.contains(#"tag: "glance""#))
        XCTAssertFalse(preferencesView.contains("SpillGlancePreferencesSection"))
        XCTAssertFalse(appDelegate.contains("SpillGlancePanelController"))
        XCTAssertFalse(settings.contains("glanceEnabled"))
        XCTAssertFalse(dashboardView.contains("toggleSpillGlance"))
        XCTAssertFalse(dashboardProcess.contains("glanceEnabledSettingsKey"))
        XCTAssertFalse(dashboardStore.contains("glanceSummary"))
        XCTAssertFalse(
            FileManager.default.fileExists(
                atPath: root.appendingPathComponent("Sources/Spill/Glance").path
            )
        )
    }

    func testWindowReleasesHostedContentWhenClosed() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let windowController = try source(
            at: "Sources/Spill/Preferences/PreferencesWindowController.swift",
            root: root
        )

        XCTAssertTrue(windowController.contains("PreferencesWindowController: NSObject, NSWindowDelegate"))
        XCTAssertTrue(windowController.contains("window.delegate = self"))
        XCTAssertTrue(windowController.contains("func windowWillClose"))
        XCTAssertTrue(windowController.contains("releaseWindowContent()"))
        XCTAssertTrue(windowController.contains("self.window = nil"))
        XCTAssertTrue(windowController.contains("window?.contentView = nil"))
        XCTAssertTrue(windowController.contains("languageObservation?.cancel()"))
        XCTAssertTrue(windowController.contains("appearanceObservation?.cancel()"))
        XCTAssertTrue(windowController.contains("window.contentMinSize = minimumSize"))
        XCTAssertTrue(windowController.contains("hostingView.sizingOptions = .minSize"))
    }

    func testPreferencesSupportsResizingSingleLayerCardsUnifiedSwitchesAndLiveLanguage() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let preferencesView = try source(at: "Sources/Spill/Preferences/PreferencesView.swift", root: root)
        let generalSection = try source(at: "Sources/Spill/Preferences/General/GeneralPreferencesSection.swift", root: root)
        let updateSection = try source(at: "Sources/Spill/Preferences/General/UpdatePreferencesSection.swift", root: root)
        let autoUpdateView = try source(at: "Sources/Spill/Preferences/General/AutomaticUpdatePreferencesView.swift", root: root)
        let windowMgmtSection = try source(at: "Sources/Spill/Preferences/WindowManagement/WindowManagementPreferencesSection.swift", root: root)
        let accessibilitySection = try source(at: "Sources/Spill/Preferences/WindowManagement/AccessibilityPreferencesSection.swift", root: root)
        let powerSection = try source(at: "Sources/Spill/Preferences/StatusCaffeine/PowerPreferencesSection.swift", root: root)
        let tokenMeteringSection = try source(at: "Sources/Spill/Preferences/TokenMetering/TokenMeteringPreferencesSection.swift", root: root)
        let aiVisibilitySection = try source(at: "Sources/Spill/Preferences/TokenMetering/Sections/TokenMeteringAIToolVisibilitySection.swift", root: root)

        // Resizable preferences layout
        XCTAssertFalse(preferencesView.contains(".frame(width: 720, height: 560)"))
        XCTAssertTrue(preferencesView.contains("minWidth: 640"))
        XCTAssertTrue(preferencesView.contains("maxWidth: .infinity"))

        // Single-layer cards in Token Metering tab
        XCTAssertFalse(preferencesView.contains("PreferenceCard(title: t(.tokenMetering)"))
        XCTAssertTrue(tokenMeteringSection.contains("PreferenceCard("))
        XCTAssertFalse(aiVisibilitySection.contains("tokenMeteringOptionBackground"))

        // Unified switch toggles across preferences sections
        XCTAssertTrue(generalSection.contains(".toggleStyle(.switch)"))
        XCTAssertTrue(autoUpdateView.contains(".toggleStyle(.switch)"))
        XCTAssertTrue(windowMgmtSection.contains(".toggleStyle(.switch)"))
        XCTAssertTrue(powerSection.contains(".toggleStyle(.switch)"))

        // Immediate language propagation without default persisted fallback
        XCTAssertTrue(generalSection.contains("UpdatePreferencesSection(store: updateStore, language: language)"))
        XCTAssertTrue(updateSection.contains("PreferencesL10n.text(key, appLanguage: language)"))
        XCTAssertTrue(autoUpdateView.contains("PreferencesL10n.text(key, appLanguage: language)"))
        XCTAssertTrue(windowMgmtSection.contains("language: language"))
        XCTAssertTrue(accessibilitySection.contains("PreferencesL10n.text(key, appLanguage: language)"))

        // Uniform full-width PreferenceCards and trailing-aligned pickers
        let preferenceCard = try source(at: "Sources/Spill/Preferences/Components/PreferenceCard.swift", root: root)
        let localSyncSection = try source(at: "Sources/Spill/Preferences/TokenMetering/Sections/TokenMeteringLocalSyncSettingsSection.swift", root: root)
        let panelStatusSection = try source(at: "Sources/Spill/Preferences/StatusCaffeine/PanelStatusPreferencesSection.swift", root: root)
        XCTAssertTrue(preferenceCard.contains(".frame(maxWidth: .infinity, alignment: .leading)"))
        XCTAssertFalse(generalSection.contains(".frame(width: 150)"))
        XCTAssertFalse(localSyncSection.contains(".frame(width: 140)"))
        XCTAssertFalse(panelStatusSection.contains(".frame(width: 180)"))
        XCTAssertFalse(windowMgmtSection.contains(".frame(width: 74)"))
        XCTAssertTrue(powerSection.contains(".labelsHidden()"))
    }

    @MainActor
    func testDashboardDetailPanelScrollsToBottomAtWidth304() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("spill-detail-scroll-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let now = Date()
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        let event = TokenUsageEvent(
            schemaVersion: 1,
            deviceID: "dev_scroll",
            projectID: "proj_scroll",
            artifactID: "art_scroll",
            runID: "run_scroll",
            spanID: "span_scroll",
            aiTool: .codex,
            taskType: .codeGeneration,
            stage: .implement,
            model: "gpt-5.4",
            inputTokens: 184_000,
            outputTokens: 14_200,
            totalTokens: 198_200,
            tokenBreakdown: TokenUsageBreakdown(
                system: 0, user: 0, history: 0, repoContext: 0, toolOutput: 0, generatedOutput: 0, unknown: 198_200
            ),
            tokenAccounting: TokenUsageAccounting(
                uncachedInputTokens: 51_520,
                cacheCreationInputTokens: 25_760,
                cacheReadInputTokens: 106_720,
                reasoningOutputTokens: 0
            ),
            latencyMS: 1850,
            createdAt: iso.string(from: now)
        )
        let usageStore = TokenUsageStore(
            fileURL: tempDir.appendingPathComponent("events.json"),
            inboxURL: tempDir.appendingPathComponent("inbox", isDirectory: true)
        )
        _ = try usageStore.appendEventsWithoutLoading([event])

        let dashboardStore = TokenUsageDashboardStore(usageStore: usageStore, loadsInitialPanelSummary: false)
        dashboardStore.setLanguage(.korean)
        dashboardStore.setSelectedPeriod(.sevenDays)
        dashboardStore.refresh(trackLiveUpdates: false, refreshesPanelSummary: false)
        let loadDeadline = Date().addingTimeInterval(0.4)
        while Date() < loadDeadline && dashboardStore.snapshot.sessions.isEmpty {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }
        let session = try XCTUnwrap(dashboardStore.snapshot.sessions.first)
        dashboardStore.selectSession(session.id)
        let selectDeadline = Date().addingTimeInterval(0.4)
        while Date() < selectDeadline && dashboardStore.snapshot.selectedSession == nil {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }

        var alias = ""
        let binding = Binding(get: { alias }, set: { alias = $0 })
        let detailView = TokenMeteringDashboardDetailPanel(
            session: session,
            snapshot: dashboardStore.snapshot,
            inputScope: .includeCache,
            aliasText: binding,
            language: .korean,
            liveUpdateMarker: TokenUsageLiveUpdateMarker(ids: [], sequence: 0),
            isLiveUpdated: { _ in false },
            clearSelection: {},
            updateAlias: { _, _ in }
        )
        .frame(width: TokenMeteringDashboardView.sideColumnWidth, height: 640)

        let hosting = NSHostingView(rootView: detailView)
        let window = NSWindow(
            contentRect: NSRect(x: -10000, y: -10000, width: 304, height: 640),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = hosting
        window.display()
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.1))
        hosting.layoutSubtreeIfNeeded()

        let scrollView = try XCTUnwrap(findScrollView(in: hosting))
        let documentView = try XCTUnwrap(scrollView.documentView)
        let visibleHeight = scrollView.contentView.bounds.height
        let contentHeight = documentView.frame.height
        XCTAssertGreaterThan(contentHeight, visibleHeight, "Detail panel should overflow 640pt height and require vertical scrolling")

        let maxScrollY = contentHeight - visibleHeight
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: maxScrollY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        XCTAssertEqual(scrollView.contentView.bounds.origin.y, maxScrollY, accuracy: 2.0)

        window.orderOut(nil)
        window.contentView = nil
    }

    @MainActor
    private func findScrollView(in view: NSView) -> NSScrollView? {
        if let scrollView = view as? NSScrollView {
            return scrollView
        }
        for subview in view.subviews {
            if let found = findScrollView(in: subview) {
                return found
            }
        }
        return nil
    }

    private func source(at relativePath: String, root: URL) throws -> String {
        try String(
            contentsOf: root.appendingPathComponent(relativePath),
            encoding: .utf8
        )
    }
}
