import AppKit
import XCTest
@testable import Spill

/// Compares the height the panel opens with against the height its real SwiftUI content lays out to.
@MainActor
final class SpillPanelHeightTests: XCTestCase {
    private let tallScreen = NSRect(x: 0, y: 0, width: 1_440, height: 1_600)
    private let lowScreen = NSRect(x: 0, y: 0, width: 1_440, height: 500)

    func testPanelOpensAtContentHeightAcrossConfigurations() async throws {
        let fixture = try await Fixture()
        defer { fixture.tearDown() }

        for language in [SpillAppLanguage.korean, .english, .japanese] {
            for moduleCount in [0, 1, 5] {
                for showsBanner in [false, true] {
                    for hasRecords in [false, true] {
                        for spacing in [6.0, 14.0, 24.0] {
                            let label = "\(language.rawValue) modules=\(moduleCount) banner=\(showsBanner) "
                                + "records=\(hasRecords) spacing=\(Int(spacing))"
                            let result = try await fixture.measure(
                                language: language,
                                moduleCount: moduleCount,
                                showsBanner: showsBanner,
                                hasRecords: hasRecords,
                                spacing: spacing,
                                visibleFrame: tallScreen
                            )
                            print("PANEL_HEIGHT \(label) content=\(result.content) panel=\(result.settled)")
                            XCTAssertEqual(result.settled, result.content.rounded(.up), accuracy: 0.5, label)
                            XCTAssertEqual(result.opened, result.settled, accuracy: 0.5, "first frame: \(label)")
                            XCTAssertEqual(result.resizeCount, 0, "resized after opening: \(label)")
                        }
                    }
                }
            }
        }
    }

    func testOpenPanelFollowsContentChangesWithOneResize() async throws {
        let fixture = try await Fixture()
        defer { fixture.tearDown() }

        let result = try await fixture.measure(
            language: .english, moduleCount: 1, showsBanner: false,
            hasRecords: true, spacing: 14, visibleFrame: tallScreen, expectsResize: true,
            afterOpen: { settings in
                for module in SpillStatusModule.defaultOrder {
                    settings.setStatusModule(module, enabled: true)
                }
            }
        )

        XCTAssertGreaterThan(result.settled, result.opened)
        XCTAssertEqual(result.settled, result.content.rounded(.up), accuracy: 0.5)
        XCTAssertEqual(result.resizeCount, 1)
    }

    func testLowScreenBoundsPanelAndScrollsToTheEnd() async throws {
        let fixture = try await Fixture()
        defer { fixture.tearDown() }

        let result = try await fixture.measure(
            language: .english, moduleCount: 5, showsBanner: true,
            hasRecords: true, spacing: 24, visibleFrame: lowScreen
        ) { scrollView in
            let document = try XCTUnwrap(scrollView.documentView)
            let end = document.frame.height - scrollView.contentView.bounds.height
            XCTAssertGreaterThan(end, 0)
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: document.isFlipped ? end : 0))
            scrollView.reflectScrolledClipView(scrollView.contentView)
            let visible = scrollView.contentView.documentVisibleRect
            XCTAssertEqual(
                document.isFlipped ? visible.maxY : visible.minY,
                document.isFlipped ? document.frame.height : 0,
                accuracy: 0.5
            )
        }

        print("PANEL_HEIGHT low-screen content=\(result.content) panel=\(result.settled)")
        XCTAssertEqual(result.settled, lowScreen.height - SpillPanelMetrics.edgeInset * 2, accuracy: 0.5)
        XCTAssertGreaterThan(result.content, result.settled)
        XCTAssertEqual(result.resizeCount, 0)
    }

    /// Writes the dark English panel to /tmp for visual review when explicitly requested.
    func testRendersDarkPanelPreview() async throws {
        guard ProcessInfo.processInfo.environment["SPILL_UI_PREVIEW"] == "1" else {
            throw XCTSkip("Set SPILL_UI_PREVIEW=1 to render the panel preview.")
        }
        let fixture = try await Fixture()
        defer { fixture.tearDown() }
        let directory = URL(fileURLWithPath: "/tmp/spill-ui-preview/panel-height", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        for (name, screen) in [("en-dark-5-modules", tallScreen), ("en-dark-5-modules-low-screen", lowScreen)] {
            _ = try await fixture.measure(
                language: .english, moduleCount: 5, showsBanner: false,
                hasRecords: true, spacing: 14, visibleFrame: screen
            ) { scrollView in
                let view = try XCTUnwrap(scrollView.window?.contentView?.subviews.first)
                let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: bitmap)
                let image = NSImage(size: view.bounds.size, flipped: false) { rect in
                    NSColor(white: 0.14, alpha: 1).setFill()
                    rect.fill()
                    return bitmap.draw(
                        in: rect, from: .zero, operation: .sourceOver,
                        fraction: 1, respectFlipped: true, hints: nil
                    )
                }
                let data = try XCTUnwrap(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
                try XCTUnwrap(data.representation(using: .png, properties: [:]))
                    .write(to: directory.appendingPathComponent("\(name).png"))
            }
        }
    }
}

private struct Measurement {
    let opened: CGFloat
    let settled: CGFloat
    let content: CGFloat
    let resizeCount: Int
}

@MainActor
private final class Fixture {
    private let suite = "SpillPanelHeightTests." + UUID().uuidString
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let defaults: UserDefaults
    private let settings: SpillSettings
    private let emptyDashboard: TokenUsageDashboardStore
    private let recordedDashboard: TokenUsageDashboardStore
    private let quietUpdates: UpdateCheckStore
    private let availableUpdates: UpdateCheckStore

    init() async throws {
        _ = NSApplication.shared
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        settings = SpillSettings(defaults: defaults)
        settings.useSpillAnimation = false
        settings.appearanceTheme = .dark

        emptyDashboard = TokenUsageDashboardStore(
            usageStore: TokenUsageStore(fileURL: directory.appendingPathComponent("empty.sqlite")),
            loadsInitialPanelSummary: false
        )
        let usageStore = TokenUsageStore(fileURL: directory.appendingPathComponent("recorded.sqlite"))
        try usageStore.appendEvent(Self.event())
        recordedDashboard = TokenUsageDashboardStore(usageStore: usageStore, loadsInitialPanelSummary: false)
        recordedDashboard.refreshPanelSummary()

        let manifest = Data("""
        {"latestVersion":"99.1.0","build":"1","minimumMacOS":"14.0",
         "downloadURL":"https://example.invalid/Spill.dmg","releaseNotesURL":"https://example.invalid",
         "publishedAt":"2026-05-17T00:00:00Z"}
        """.utf8)
        let currentMacOS = try XCTUnwrap(DottedVersion("26.0"))
        func updates(_ version: String) -> UpdateCheckStore {
            UpdateCheckStore(
                checker: UpdateChecker(currentVersion: version, currentMacOS: currentMacOS) { _ in manifest },
                openURL: { _ in }, copyText: { _ in },
                defaults: UserDefaults(suiteName: "SpillPanelHeightTests.updates." + UUID().uuidString) ?? .standard
            )
        }
        quietUpdates = updates("26.1.0")
        availableUpdates = updates("26.1.0")
        availableUpdates.checkForUpdates(source: "test")

        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while !availableUpdates.canOpenUpdate || recordedDashboard.panelSummary.eventCount == 0,
              ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(availableUpdates.showsDashboardUpdateStatus)
        XCTAssertEqual(recordedDashboard.panelSummary.eventCount, 1)
    }

    func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }

    func measure(
        language: SpillAppLanguage,
        moduleCount: Int,
        showsBanner: Bool,
        hasRecords: Bool,
        spacing: Double,
        visibleFrame: NSRect,
        expectsResize: Bool = false,
        inspect: (NSScrollView) throws -> Void = { _ in },
        afterOpen: (SpillSettings) -> Void = { _ in }
    ) async throws -> Measurement {
        settings.appLanguage = language
        settings.panelSectionSpacing = spacing
        for (index, module) in SpillStatusModule.defaultOrder.enumerated() {
            settings.setStatusModule(module, enabled: index < moduleCount)
        }
        let controller = SpillPanelController(
            settings: settings,
            panelStore: PanelStore(settings: settings),
            tokenUsageDashboardStore: hasRecords ? recordedDashboard : emptyDashboard,
            windowActionStore: WindowActionStore(isAccessibilityTrusted: { false }),
            updateStore: showsBanner ? availableUpdates : quietUpdates,
            sleepGuard: SleepGuardController(),
            visibleFrameOverride: visibleFrame
        )
        let existing = Set(NSApp.windows.map(ObjectIdentifier.init))
        controller.show(dismissOnOutsideInteraction: false, tokenUsageAlreadyRefreshed: true)
        let panel = try XCTUnwrap(
            NSApp.windows.first { $0 is NSPanel && !existing.contains(ObjectIdentifier($0)) }
        )
        defer {
            controller.hide(animated: false)
            panel.contentView = nil
        }
        let opened = panel.frame.height
        let counter = ResizeCounter(window: panel)
        defer { counter.stop() }
        afterOpen(settings)
        if expectsResize {
            // A loaded machine can take longer than the settle delay below to lay out the change.
            let deadline = ContinuousClock.now.advanced(by: .seconds(2))
            while counter.count == 0, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(10))
            }
        }
        try await Task.sleep(for: .milliseconds(60))
        let settled = panel.frame.height
        let resizeCount = counter.count
        let scrollView = try XCTUnwrap(panel.contentView.flatMap(Self.scrollView(in:)))
        try inspect(scrollView)

        // A panel far shorter than its content makes the document view report the content height alone.
        var probe = panel.frame
        probe.size.height = SpillPanelMetrics.minimumSize.height
        panel.setFrame(probe, display: true)
        panel.contentView?.layoutSubtreeIfNeeded()
        let content = try XCTUnwrap(scrollView.documentView).frame.height

        return Measurement(opened: opened, settled: settled, content: content, resizeCount: resizeCount)
    }

    private static func scrollView(in view: NSView) -> NSScrollView? {
        if let scrollView = view as? NSScrollView {
            return scrollView
        }
        return view.subviews.lazy.compactMap(scrollView(in:)).first
    }

    private static func event() -> TokenUsageEvent {
        TokenUsageEvent(
            schemaVersion: 1, deviceID: "device_local", projectID: "project_local", artifactID: "artifact_one",
            runID: "run_local_01", spanID: "span_local_01", aiTool: .codex, taskType: .analysis, stage: .plan,
            model: "local-manual", inputTokens: 100, outputTokens: 50, totalTokens: 150,
            tokenBreakdown: TokenUsageBreakdown(
                system: 10, user: 20, history: 20, repoContext: 30, toolOutput: 20, generatedOutput: 50
            ),
            tokenAccounting: nil, latencyMS: 20,
            createdAt: ISO8601DateFormatter.tokenUsage.string(from: Date())
        )
    }
}

@MainActor
private final class ResizeCounter {
    private(set) var count = 0
    private var token: NSObjectProtocol?

    init(window: NSWindow) {
        token = NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification, object: window, queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.count += 1 }
        }
    }

    func stop() {
        if let token {
            NotificationCenter.default.removeObserver(token)
        }
        token = nil
    }
}
