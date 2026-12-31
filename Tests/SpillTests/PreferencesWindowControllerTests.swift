import XCTest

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
    }

    private func source(at relativePath: String, root: URL) throws -> String {
        try String(
            contentsOf: root.appendingPathComponent(relativePath),
            encoding: .utf8
        )
    }
}
