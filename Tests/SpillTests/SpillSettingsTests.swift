import XCTest
import CoreGraphics
@testable import Spill

@MainActor
final class SpillSettingsTests: XCTestCase {
    func testStatusModuleSettingsDefaultToAllModulesEnabledInDefaultOrder() {
        let defaults = makeDefaults()
        let settings = SpillSettings(defaults: defaults)

        XCTAssertEqual(settings.appLanguage, .automatic)
        XCTAssertEqual(settings.enabledStatusModules, [.cpu, .memory, .storage, .network, .gpu])
        XCTAssertEqual(settings.enabledMenuBarStatusItems, [.cpu, .memory])
        XCTAssertFalse(settings.tokenUsageDashboardOnboardingPreviewEnabled)
        XCTAssertEqual(settings.tokenUsageInputScope, .includeCache)
        XCTAssertEqual(settings.menuBarMetricPresentationMode(for: .cpu), .text)
        XCTAssertEqual(settings.menuBarMetricPresentationMode(for: .memory), .text)
        XCTAssertEqual(settings.menuBarMetricPresentationMode(for: .network), .off)
        XCTAssertEqual(settings.menuBarStatusLayoutStyle, .inline)
        XCTAssertFalse(settings.menuBarStatusCompactMode)
        XCTAssertFalse(settings.menuBarStatusSplitGroups)
        XCTAssertEqual(settings.menuBarStatusPrecision, .tenths)
        XCTAssertEqual(settings.menuBarStatusHighlightThreshold, .seventy)
        XCTAssertEqual(settings.menuBarStatusFontSize, 13.5)
        XCTAssertFalse(settings.menuBarStatusTextBold)
        XCTAssertEqual(settings.menuBarTriggerIconStyle, .catLoaf)
        XCTAssertEqual(settings.sleepGuardDefaultDuration, .fifteenMinutes)
        XCTAssertFalse(settings.sleepGuardAllowsIndefinite)
        XCTAssertFalse(settings.sleepGuardShowsRemainingInMenuBar)
        XCTAssertTrue(settings.sleepGuardKeepsDisplayAwake)
        XCTAssertFalse(settings.availableSleepGuardDurations.contains(.indefinitely))
        XCTAssertEqual(settings.shortcutKey(for: .leftHalf), .leftArrow)
        XCTAssertEqual(settings.shortcutKey(for: .rightHalf), .rightArrow)
        XCTAssertEqual(settings.shortcutKey(for: .topHalf), .upArrow)
        XCTAssertEqual(settings.shortcutKey(for: .bottomHalf), .downArrow)
        XCTAssertEqual(settings.shortcutKey(for: .center), .c)
        XCTAssertEqual(settings.shortcutKey(for: .maximize), .returnKey)
        XCTAssertEqual(settings.shortcutKey(for: .topLeft), .u)
        XCTAssertEqual(settings.shortcutKey(for: .topRight), .i)
        XCTAssertEqual(settings.shortcutKey(for: .bottomLeft), .j)
        XCTAssertEqual(settings.shortcutKey(for: .bottomRight), .k)
        XCTAssertEqual(settings.shortcutKey(for: .previousDisplay), .leftArrow)
        XCTAssertEqual(settings.shortcutKey(for: .nextDisplay), .rightArrow)
        XCTAssertEqual(settings.shortcutKey(for: .restore), .deleteKey)
        XCTAssertEqual(settings.shortcutKey(for: .topHalf).shortcutLabel, "⌃⌥↑")
        XCTAssertEqual(settings.shortcutKey(for: .bottomHalf).shortcutLabel, "⌃⌥↓")
        XCTAssertEqual(settings.privateUsageUploadEnvironment, .defaultValue)
        XCTAssertFalse(settings.privateUsageUploadEnabled)
        XCTAssertEqual(settings.shortcutKey(for: .restore).shortcutLabel, "⌃⌥⌫")
        XCTAssertEqual(
            settings.shortcutKey(for: .previousDisplay).shortcutLabel(with: .display),
            "⌃⌥⌘←"
        )
        XCTAssertEqual(settings.shortcutKey(for: .bottomLeft).pickerTitle, "J")
    }

    func testPrivateUsageUploadOptionPersists() {
        let defaults = makeDefaults()
        let settings = SpillSettings(defaults: defaults)

        XCTAssertFalse(settings.privateUsageUploadEnabled)

        settings.privateUsageUploadEnabled = true

        let reloadedSettings = SpillSettings(defaults: defaults)
        XCTAssertTrue(reloadedSettings.privateUsageUploadEnabled)
    }

    func testTokenUsageInputScopePersists() {
        let defaults = makeDefaults()
        let settings = SpillSettings(defaults: defaults)

        settings.tokenUsageInputScope = .freshOnly

        XCTAssertEqual(defaults.string(forKey: "tokenUsageInputScope"), "fresh-only")
        XCTAssertEqual(SpillSettings(defaults: defaults).tokenUsageInputScope, .freshOnly)
    }

    func testTokenUsageInputScopeNormalizesInvalidPersistedValue() {
        let defaults = makeDefaults()
        defaults.set("unexpected-scope", forKey: "tokenUsageInputScope")

        XCTAssertEqual(SpillSettings(defaults: defaults).tokenUsageInputScope, .includeCache)
    }

    func testTokenUsageInputScopeReloadsAfterAnotherProcessPersistsIt() {
        let defaults = makeDefaults()
        let settings = SpillSettings(defaults: defaults)
        defaults.set(TokenUsageInputScope.freshOnly.rawValue, forKey: "tokenUsageInputScope")

        settings.reloadTokenUsageInputScopeFromDefaults()

        XCTAssertEqual(settings.tokenUsageInputScope, .freshOnly)
    }

    func testHiddenTokenUsageAIToolsPersistAndNormalizeUnknownValues() {
        let defaults = makeDefaults()
        defaults.set(["claude", "openai", "unknown", "claude"], forKey: "hiddenTokenUsageAITools")

        let settings = SpillSettings(defaults: defaults)

        XCTAssertTrue(settings.isTokenUsageAIToolVisible(.codex))
        XCTAssertFalse(settings.isTokenUsageAIToolVisible(.claude))
        XCTAssertTrue(settings.isTokenUsageAIToolVisible(.openAI))
        XCTAssertEqual(settings.hiddenTokenUsageAITools, [.claude])

        settings.setLocalAITool(.antigravity, isVisible: false)
        settings.setLocalAITool(.claude, isVisible: true)

        XCTAssertTrue(settings.isTokenUsageAIToolVisible(.claude))
        XCTAssertFalse(settings.isTokenUsageAIToolVisible(.antigravity))
        XCTAssertFalse(settings.isLocalAIToolVisible(.antigravity))
        XCTAssertEqual(defaults.stringArray(forKey: "hiddenTokenUsageAITools"), ["antigravity"])
        XCTAssertEqual(defaults.stringArray(forKey: "hiddenLocalAIToolKinds"), ["antigravity"])

        let reloadedSettings = SpillSettings(defaults: defaults)
        XCTAssertTrue(reloadedSettings.isTokenUsageAIToolVisible(.claude))
        XCTAssertFalse(reloadedSettings.isTokenUsageAIToolVisible(.antigravity))
        XCTAssertFalse(reloadedSettings.isLocalAIToolVisible(.antigravity))
    }

    func testUnsupportedStoredLocalAIToolIsRemovedOnLoad() {
        let defaults = makeDefaults()
        defaults.set(["antigravity", "ollama"], forKey: "hiddenLocalAIToolKinds")

        let settings = SpillSettings(defaults: defaults)

        XCTAssertEqual(settings.hiddenLocalAIToolKinds, [.antigravity])
        XCTAssertEqual(defaults.stringArray(forKey: "hiddenLocalAIToolKinds"), ["antigravity"])
    }

    func testPrivateUsageUploadOptionIsScopedByEnvironment() {
        let defaults = makeDefaults()
        let settings = SpillSettings(defaults: defaults)

        settings.privateUsageUploadEnvironment = .production
        settings.privateUsageUploadEnabled = true
        settings.privateUsageUploadEnvironment = .development

        XCTAssertFalse(settings.privateUsageUploadEnabled)

        settings.privateUsageUploadEnabled = true
        settings.privateUsageUploadEnvironment = .production

        XCTAssertTrue(settings.privateUsageUploadEnabled)

        let reloadedSettings = SpillSettings(defaults: defaults)
        XCTAssertEqual(reloadedSettings.privateUsageUploadEnvironment, .production)
        XCTAssertTrue(reloadedSettings.privateUsageUploadEnabled)

        reloadedSettings.privateUsageUploadEnvironment = .development
        XCTAssertTrue(reloadedSettings.privateUsageUploadEnabled)
    }

    func testSleepGuardDisplayAwakeDefaultsOn() {
        let defaults = makeDefaults()
        let settings = SpillSettings(defaults: defaults)

        XCTAssertTrue(settings.sleepGuardKeepsDisplayAwake)
        XCTAssertFalse(settings.sleepGuardShowsRemainingInMenuBar)
        XCTAssertEqual(settings.sleepGuardDefaultDuration, .fifteenMinutes)
        XCTAssertFalse(settings.sleepGuardAllowsIndefinite)
    }

    func testLegacySleepGuardDisplayAwakeFalseMigratesToOn() {
        let defaults = makeDefaults()
        defaults.set(false, forKey: "sleepGuardKeepsDisplayAwake")

        let settings = SpillSettings(defaults: defaults)

        XCTAssertTrue(settings.sleepGuardKeepsDisplayAwake)
        XCTAssertTrue(defaults.bool(forKey: "sleepGuardKeepsDisplayAwake"))
        XCTAssertTrue(defaults.bool(forKey: "sleepGuardDisplayAwakeDefaultMigrated"))
    }

    func testSleepGuardDisplayAwakeCanBeDisabledAfterMigration() {
        let defaults = makeDefaults()
        defaults.set(true, forKey: "sleepGuardDisplayAwakeDefaultMigrated")
        defaults.set(false, forKey: "sleepGuardKeepsDisplayAwake")

        let settings = SpillSettings(defaults: defaults)

        XCTAssertFalse(settings.sleepGuardKeepsDisplayAwake)
    }

    func testRefreshIntervalNormalizeNonFiniteDefaults() {
        let defaults = makeDefaults()
        defaults.set(Double.infinity, forKey: "refreshInterval")

        let settings = SpillSettings(defaults: defaults)

        XCTAssertEqual(settings.refreshInterval, 15)
    }

    func testRefreshIntervalClampAssignedValues() {
        let defaults = makeDefaults()
        let settings = SpillSettings(defaults: defaults)

        settings.refreshInterval = -1

        XCTAssertEqual(settings.refreshInterval, 5)
        XCTAssertEqual(defaults.double(forKey: "refreshInterval"), 5)
    }

    func testPowerAndSleepGuardSettingsPersist() {
        let defaults = makeDefaults()
        let settings = SpillSettings(defaults: defaults)

        settings.sleepGuardKeepsDisplayAwake = true
        settings.sleepGuardShowsRemainingInMenuBar = true
        settings.sleepGuardAllowsIndefinite = true
        settings.sleepGuardDefaultDuration = .indefinitely

        XCTAssertTrue(defaults.bool(forKey: "sleepGuardKeepsDisplayAwake"))
        XCTAssertTrue(defaults.bool(forKey: "sleepGuardShowsRemainingInMenuBar"))
        XCTAssertTrue(defaults.bool(forKey: "sleepGuardAllowsIndefinite"))
        XCTAssertEqual(defaults.integer(forKey: "sleepGuardDefaultDuration"), SleepGuardDuration.indefinitely.rawValue)

        let reloadedSettings = SpillSettings(defaults: defaults)
        XCTAssertEqual(reloadedSettings.sleepGuardDefaultDuration, .indefinitely)
        XCTAssertTrue(reloadedSettings.sleepGuardShowsRemainingInMenuBar)
        XCTAssertTrue(reloadedSettings.sleepGuardAllowsIndefinite)
    }

    func testSleepGuardDefaultDurationNormalizesUnknownValue() {
        let defaults = makeDefaults()
        defaults.set(999, forKey: "sleepGuardDefaultDuration")

        let settings = SpillSettings(defaults: defaults)

        XCTAssertEqual(settings.sleepGuardDefaultDuration, .fifteenMinutes)
    }

    func testIndefiniteSleepGuardDurationRequiresWarningFlag() {
        let defaults = makeDefaults()
        defaults.set(SleepGuardDuration.indefinitely.rawValue, forKey: "sleepGuardDefaultDuration")

        let settings = SpillSettings(defaults: defaults)

        XCTAssertEqual(settings.sleepGuardDefaultDuration, .fifteenMinutes)
        XCTAssertFalse(settings.availableSleepGuardDurations.contains(.indefinitely))

        let allowedDefaults = makeDefaults()
        allowedDefaults.set(true, forKey: "sleepGuardAllowsIndefinite")
        allowedDefaults.set(SleepGuardDuration.indefinitely.rawValue, forKey: "sleepGuardDefaultDuration")

        let allowedSettings = SpillSettings(defaults: allowedDefaults)

        XCTAssertEqual(allowedSettings.sleepGuardDefaultDuration, .indefinitely)
        XCTAssertTrue(allowedSettings.availableSleepGuardDurations.contains(.indefinitely))

        allowedSettings.sleepGuardAllowsIndefinite = false

        XCTAssertEqual(allowedSettings.sleepGuardDefaultDuration, .fifteenMinutes)
        XCTAssertFalse(allowedSettings.availableSleepGuardDurations.contains(.indefinitely))
    }

    func testStatusModuleEnabledStatePersists() {
        let defaults = makeDefaults()
        let settings = SpillSettings(defaults: defaults)

        settings.setStatusModule(.cpu, enabled: false)
        settings.setStatusModule(.network, enabled: false)
        settings.setStatusModule(.gpu, enabled: false)

        XCTAssertFalse(settings.isStatusModuleEnabled(.cpu))
        XCTAssertTrue(settings.isStatusModuleEnabled(.memory))
        XCTAssertTrue(settings.isStatusModuleEnabled(.storage))
        XCTAssertFalse(settings.isStatusModuleEnabled(.gpu))
        XCTAssertFalse(settings.isStatusModuleEnabled(.network))
        XCTAssertEqual(defaults.stringArray(forKey: "enabledStatusModules"), ["memory", "storage"])

        let reloadedSettings = SpillSettings(defaults: defaults)
        XCTAssertFalse(reloadedSettings.isStatusModuleEnabled(.network))
        XCTAssertFalse(reloadedSettings.isStatusModuleEnabled(.gpu))
    }

    func testLegacyEnabledStatusModulesMigrateNetworkDefaultOnce() {
        let defaults = makeDefaults()
        defaults.set(["cpu", "memory", "storage"], forKey: "enabledStatusModules")

        let settings = SpillSettings(defaults: defaults)

        XCTAssertTrue(settings.isStatusModuleEnabled(.network))
        XCTAssertEqual(defaults.stringArray(forKey: "enabledStatusModules"), ["cpu", "memory", "storage", "network", "gpu"])

        settings.setStatusModule(.network, enabled: false)

        let reloadedSettings = SpillSettings(defaults: defaults)
        XCTAssertFalse(reloadedSettings.isStatusModuleEnabled(.network))
        XCTAssertEqual(defaults.stringArray(forKey: "enabledStatusModules"), ["cpu", "memory", "storage", "gpu"])
    }

    func testGPUDefaultMigrationPreservesLaterOptOut() {
        let defaults = makeDefaults()
        defaults.set(["cpu", "memory", "storage", "network"], forKey: "enabledStatusModules")
        defaults.set(true, forKey: "statusModuleNetworkDefaultEnabledMigrated")

        let settings = SpillSettings(defaults: defaults)
        XCTAssertTrue(settings.isStatusModuleEnabled(.gpu))
        XCTAssertTrue(defaults.bool(forKey: "statusModuleGPUDefaultEnabledMigrated"))

        settings.setStatusModule(.gpu, enabled: false)
        XCTAssertFalse(SpillSettings(defaults: defaults).isStatusModuleEnabled(.gpu))
        XCTAssertEqual(defaults.stringArray(forKey: "enabledStatusModules"), ["cpu", "memory", "storage", "network"])
    }

    func testMenuBarStatusItemsPersistAndDriveRefreshRequirements() {
        let defaults = makeDefaults()
        let settings = SpillSettings(defaults: defaults)

        settings.setStatusModule(.memory, enabled: false)
        settings.setStatusModule(.network, enabled: false)
        settings.setMenuBarStatusItem(.memory, enabled: false)
        settings.setMenuBarStatusItem(.caffeine, enabled: true)
        settings.setMenuBarStatusItem(.network, enabled: true)
        settings.setMenuBarStatusItem(.ai, enabled: true)

        XCTAssertTrue(settings.isMenuBarStatusItemEnabled(.cpu))
        XCTAssertFalse(settings.isMenuBarStatusItemEnabled(.memory))
        XCTAssertTrue(settings.isMenuBarStatusItemEnabled(.caffeine))
        XCTAssertFalse(settings.isMenuBarStatusItemEnabled(.gpu))
        XCTAssertTrue(settings.isMenuBarStatusItemEnabled(.network))
        XCTAssertTrue(settings.isMenuBarStatusItemEnabled(.ai))
        XCTAssertEqual(defaults.stringArray(forKey: "enabledMenuBarStatusItems"), ["cpu", "caffeine", "network", "ai"])
        XCTAssertEqual(settings.visiblePanelStatusModules, [.cpu, .storage, .gpu])
        XCTAssertEqual(settings.statusModulesRequiredForRefresh, [.cpu, .storage, .network, .gpu])

        settings.menuBarTriggerIconStyle = .catStretch

        XCTAssertEqual(settings.statusModulesRequiredForRefresh, [.cpu, .storage, .network, .gpu])
    }

    func testMenuBarStatusKeepsDisabledPanelModuleRefreshingWhenShownInMenuBar() {
        let defaults = makeDefaults()
        let settings = SpillSettings(defaults: defaults)

        settings.setStatusModule(.memory, enabled: false)

        XCTAssertTrue(settings.isMenuBarStatusItemEnabled(.memory))
        XCTAssertEqual(settings.visiblePanelStatusModules, [.cpu, .storage, .network, .gpu])
        XCTAssertEqual(settings.statusModulesRequiredForRefresh, [.cpu, .memory, .storage, .network, .gpu])
    }

    func testLegacyGPUStatusModuleSettingsPreserveGPUAndStorage() {
        let defaults = makeDefaults()
        defaults.set(["gpu", "cpu"], forKey: "enabledStatusModules")

        let settings = SpillSettings(defaults: defaults)

        XCTAssertEqual(settings.enabledStatusModules, [.gpu, .cpu, .storage, .network])
        XCTAssertTrue(settings.isStatusModuleEnabled(.gpu))
    }

    func testRetiredMenuItemPreferencesDoNotAlterRetainedSettings() {
        let defaults = makeDefaults()
        defaults.set("selectedOnly", forKey: "displayMode")
        defaults.set(["legacy-item"], forKey: "selectedItemKeys")
        defaults.set(["legacy-hidden"], forKey: "hiddenItemKeys")
        defaults.set(false, forKey: "autoRefreshEnabled")
        defaults.set(30.0, forKey: "refreshInterval")
        defaults.set(["storage"], forKey: "enabledStatusModules")
        defaults.set(true, forKey: "statusModuleNetworkDefaultEnabledMigrated")
        defaults.set(true, forKey: "statusModuleGPUDefaultEnabledMigrated")
        defaults.set(false, forKey: "hotKeyEnabled")

        let settings = SpillSettings(defaults: defaults)

        XCTAssertEqual(settings.refreshInterval, 30)
        XCTAssertEqual(settings.enabledStatusModules, [.storage])
        XCTAssertFalse(settings.hotKeyEnabled)
        XCTAssertEqual(defaults.stringArray(forKey: "selectedItemKeys"), ["legacy-item"])
        XCTAssertEqual(defaults.stringArray(forKey: "hiddenItemKeys"), ["legacy-hidden"])
        XCTAssertEqual(defaults.string(forKey: "displayMode"), "selectedOnly")
    }

    func testMenuBarStatusItemsNormalizeUnknownValues() {
        let defaults = makeDefaults()
        defaults.set(["caffeine", "ai", "unknown", "cpu"], forKey: "enabledMenuBarStatusItems")

        let settings = SpillSettings(defaults: defaults)

        XCTAssertEqual(settings.enabledMenuBarStatusItems, [.cpu, .caffeine, .ai])
    }

    func testAppearanceThemeDefaultsToSystemAndPersists() {
        let defaults = makeDefaults()
        let settings = SpillSettings(defaults: defaults)
        XCTAssertEqual(settings.appearanceTheme, .system)

        settings.appearanceTheme = .dark
        XCTAssertEqual(defaults.string(forKey: "appearanceTheme"), "dark")

        let reloadedSettings = SpillSettings(defaults: defaults)
        XCTAssertEqual(reloadedSettings.appearanceTheme, .dark)
    }

    func testAppearanceThemeNormalizesInvalidValue() {
        let defaults = makeDefaults()
        defaults.set("bogus-theme", forKey: "appearanceTheme")
        let settings = SpillSettings(defaults: defaults)
        XCTAssertEqual(settings.appearanceTheme, .system)
    }

    func testReloadAppearanceThemeFromDefaultsPicksUpExternalChange() {
        let defaults = makeDefaults()
        let settings = SpillSettings(defaults: defaults)
        XCTAssertEqual(settings.appearanceTheme, .system)

        defaults.set("light", forKey: "appearanceTheme")
        settings.reloadAppearanceThemeFromDefaults()
        XCTAssertEqual(settings.appearanceTheme, .light)
    }

    func testMenuBarStatusOptionsPersist() {
        let defaults = makeDefaults()
        let settings = SpillSettings(defaults: defaults)

        settings.setMenuBarMetricPresentationMode(.chart, for: .cpu)
        settings.setMenuBarMetricPresentationMode(.off, for: .memory)
        settings.setMenuBarMetricPresentationMode(.text, for: .network)
        settings.menuBarStatusLayoutStyle = .stacked
        settings.menuBarStatusCompactMode = true
        settings.menuBarStatusSplitGroups = true
        settings.menuBarStatusPrecision = .tenths
        settings.menuBarStatusHighlightThreshold = .ninety
        settings.menuBarStatusFontSize = 14.5
        settings.menuBarStatusTextBold = true
        settings.menuBarTriggerIconStyle = .catStretch

        XCTAssertEqual(
            defaults.dictionary(forKey: "menuBarMetricPresentationStyles") as? [String: String],
            ["cpu": "chart", "memory": "text", "network": "text"]
        )
        XCTAssertEqual(defaults.string(forKey: "menuBarStatusLayoutStyle"), "stacked")
        XCTAssertTrue(defaults.bool(forKey: "menuBarStatusCompactMode"))
        XCTAssertTrue(defaults.bool(forKey: "menuBarStatusSplitGroups"))
        XCTAssertEqual(defaults.integer(forKey: "menuBarStatusPrecision"), 1)
        XCTAssertEqual(defaults.integer(forKey: "menuBarStatusHighlightThreshold"), 90)
        XCTAssertEqual(defaults.double(forKey: "menuBarStatusFontSize"), 14.5)
        XCTAssertTrue(defaults.bool(forKey: "menuBarStatusTextBold"))
        XCTAssertEqual(defaults.string(forKey: "menuBarTriggerIconStyle"), "cat_stretch")

        let reloadedSettings = SpillSettings(defaults: defaults)
        XCTAssertEqual(reloadedSettings.menuBarMetricPresentationMode(for: .cpu), .chart)
        XCTAssertEqual(reloadedSettings.menuBarMetricPresentationMode(for: .memory), .off)
        XCTAssertEqual(reloadedSettings.menuBarMetricPresentationMode(for: .network), .text)
        XCTAssertEqual(reloadedSettings.menuBarStatusLayoutStyle, .stacked)
        XCTAssertTrue(reloadedSettings.menuBarStatusCompactMode)
        XCTAssertTrue(reloadedSettings.menuBarStatusSplitGroups)
        XCTAssertEqual(reloadedSettings.menuBarStatusPrecision, .tenths)
        XCTAssertEqual(reloadedSettings.menuBarStatusHighlightThreshold, .ninety)
        XCTAssertEqual(reloadedSettings.menuBarStatusFontSize, 14.5)
        XCTAssertTrue(reloadedSettings.menuBarStatusTextBold)
        XCTAssertEqual(reloadedSettings.menuBarTriggerIconStyle, .catStretch)
    }

    func testAppLanguagePersistsAndNormalizesUnknownValues() {
        let defaults = makeDefaults()
        let settings = SpillSettings(defaults: defaults)

        settings.appLanguage = .korean

        XCTAssertEqual(defaults.string(forKey: SpillAppLanguage.defaultsKey), "korean")
        XCTAssertEqual(SpillSettings(defaults: defaults).appLanguage, .korean)

        defaults.set("bad-language", forKey: SpillAppLanguage.defaultsKey)

        XCTAssertEqual(SpillSettings(defaults: defaults).appLanguage, .automatic)
    }

    func testAppLanguageReloadsExternalDefaultChanges() {
        let defaults = makeDefaults()
        let settings = SpillSettings(defaults: defaults)

        settings.appLanguage = .english
        defaults.set(SpillAppLanguage.korean.rawValue, forKey: SpillAppLanguage.defaultsKey)

        XCTAssertEqual(settings.appLanguage, .english)

        settings.reloadAppLanguageFromDefaults()

        XCTAssertEqual(settings.appLanguage, .korean)
    }

    func testDashboardHelperUsesMainAppDefaultsDomain() {
        XCTAssertNil(SpillSettings.sharedDefaultsSuiteName(
            bundleIdentifier: "dev.spill.Spill",
            arguments: [],
            environment: [:]
        ))
        XCTAssertEqual(
            SpillSettings.sharedDefaultsSuiteName(
                bundleIdentifier: "dev.spill.Spill.TokenDashboard",
                arguments: [],
                environment: [:]
            ),
            "dev.spill.Spill"
        )
        XCTAssertEqual(
            SpillSettings.sharedDefaultsSuiteName(
                bundleIdentifier: "dev.spill.Spill.TokenDashboard",
                arguments: [TokenMeteringDashboardProcess.standaloneArgument],
                environment: [TokenMeteringDashboardProcess.mainBundleIdentifierEnvironmentKey: "com.example.Spill"]
            ),
            "com.example.Spill"
        )
    }

    func testPreferencesLocalizationCoversSupportedLanguages() {
        XCTAssertEqual(
            PreferencesL10n.text(.preferencesWindowTitle, appLanguage: .english),
            "Spill Preferences"
        )
        XCTAssertEqual(PreferencesL10n.text(.general, appLanguage: .korean), "일반")
        XCTAssertEqual(PreferencesL10n.text(.menuBarAndNotch, appLanguage: .japanese), "メニューバー")
        XCTAssertEqual(
            PreferencesL10n.languageDetail(.automatic, appLanguage: .korean),
            "macOS 언어를 따릅니다"
        )
        XCTAssertEqual(
            PreferencesL10n.upToDate(version: "1.2.3", appLanguage: .korean),
            "Spill은 최신 상태입니다 (1.2.3)."
        )
        XCTAssertEqual(PreferencesL10n.text(.inline, appLanguage: .korean), "가로")
        XCTAssertEqual(PreferencesL10n.text(.clockAreaStatus, appLanguage: .korean), "시계 옆 상태")
        XCTAssertEqual(PreferencesL10n.text(.clockAreaTextSize, appLanguage: .korean), "시계 옆 텍스트 크기")
        XCTAssertEqual(PreferencesL10n.text(.iconOnly, appLanguage: .japanese), "アイコンのみ")
    }

    func testAppLocalizationCoversNativeShellAndPanelText() {
        XCTAssertEqual(AppL10n.text(.showSpillPanel, appLanguage: .english), "Show Spill Panel")
        XCTAssertEqual(AppL10n.text(.showSpillPanel, appLanguage: .korean), "Spill 패널 보기")
        XCTAssertEqual(AppL10n.text(.statusDetails, appLanguage: .japanese), "状態詳細")
        XCTAssertEqual(AppL10n.text(.webSyncEnabled, appLanguage: .english), "Web sync on")
        XCTAssertEqual(AppL10n.text(.webSyncEnabled, appLanguage: .korean), "웹 동기화 켜짐")
        XCTAssertEqual(AppL10n.sleepDurationTitle(.fifteenMinutes, appLanguage: .korean), "15분")
        XCTAssertEqual(AppL10n.statusModuleTitle(.memory, appLanguage: .japanese), "メモリ")
        XCTAssertEqual(
            AppL10n.eventsSummary(eventCount: 2, task: "코드 작성 10", source: "출력 5", appLanguage: .korean),
            "기록 2개 / 코드 작성 10 / 출력 5"
        )
        XCTAssertEqual(
            AppL10n.eventsSummary(eventCount: 10_000, task: "Analysis 10K", source: "AI response 1K", appLanguage: .english),
            "10,000 records / Analysis 10K / AI response 1K"
        )
        XCTAssertEqual(
            AppL10n.eventsSummary(eventCount: 115_328, task: "분석 10K", source: "응답 1K", appLanguage: .korean),
            "기록 115,328개 / 분석 10K / 응답 1K"
        )
        XCTAssertEqual(AppL10n.windowActionTitle(.restore, appLanguage: .japanese), "復元")
    }

    func testTokenDashboardOnboardingPreviewSettingPersists() {
        let defaults = makeDefaults()
        let settings = SpillSettings(defaults: defaults)

        settings.tokenUsageDashboardOnboardingPreviewEnabled = true

        XCTAssertTrue(defaults.bool(forKey: "tokenUsageDashboardOnboardingPreviewEnabled"))

        let reloadedSettings = SpillSettings(defaults: defaults)
        XCTAssertTrue(reloadedSettings.tokenUsageDashboardOnboardingPreviewEnabled)
    }

    func testMenuBarStatusOptionsNormalizeUnknownValues() {
        let defaults = makeDefaults()
        defaults.set("bad-presentation", forKey: "menuBarStatusPresentationStyle")
        defaults.set(
            ["cpu": "bad-presentation", "memory": "chart", "network": 7, "ai": "chart"],
            forKey: "menuBarMetricPresentationStyles"
        )
        defaults.set("bad-layout", forKey: "menuBarStatusLayoutStyle")
        defaults.set(9, forKey: "menuBarStatusPrecision")
        defaults.set(12, forKey: "menuBarStatusHighlightThreshold")
        defaults.set(Double.nan, forKey: "menuBarStatusFontSize")
        defaults.set("bad-trigger", forKey: "menuBarTriggerIconStyle")

        let settings = SpillSettings(defaults: defaults)

        XCTAssertEqual(settings.menuBarStatusPresentationStyle(for: .cpu), .text)
        XCTAssertEqual(settings.menuBarStatusPresentationStyle(for: .memory), .chart)
        XCTAssertEqual(settings.menuBarStatusPresentationStyle(for: .network), .text)
        XCTAssertEqual(settings.menuBarStatusLayoutStyle, .inline)
        XCTAssertEqual(settings.menuBarStatusPrecision, .tenths)
        XCTAssertEqual(settings.menuBarStatusHighlightThreshold, .seventy)
        XCTAssertEqual(settings.menuBarStatusFontSize, 13.5)
        XCTAssertEqual(settings.menuBarTriggerIconStyle, .catLoaf)
    }

    func testLegacyGlobalPresentationStyleMigratesToEveryGraphMetric() {
        let defaults = makeDefaults()
        defaults.set("chart", forKey: "menuBarStatusPresentationStyle")
        defaults.set(["cpu", "memory", "network"], forKey: "enabledMenuBarStatusItems")

        let settings = SpillSettings(defaults: defaults)

        XCTAssertEqual(settings.menuBarMetricPresentationMode(for: .cpu), .chart)
        XCTAssertEqual(settings.menuBarMetricPresentationMode(for: .memory), .chart)
        XCTAssertEqual(settings.menuBarMetricPresentationMode(for: .network), .chart)
        XCTAssertEqual(
            defaults.dictionary(forKey: "menuBarMetricPresentationStyles") as? [String: String],
            ["cpu": "chart", "memory": "chart", "network": "chart"]
        )
    }

    func testMetricPresentationModesRemainIndependentAndOffPreservesStyle() {
        let defaults = makeDefaults()
        let settings = SpillSettings(defaults: defaults)

        settings.setMenuBarMetricPresentationMode(.chart, for: .cpu)
        settings.setMenuBarMetricPresentationMode(.off, for: .memory)
        settings.setMenuBarMetricPresentationMode(.text, for: .network)

        XCTAssertEqual(settings.menuBarMetricPresentationMode(for: .cpu), .chart)
        XCTAssertEqual(settings.menuBarMetricPresentationMode(for: .memory), .off)
        XCTAssertEqual(settings.menuBarMetricPresentationMode(for: .network), .text)
        XCTAssertEqual(settings.statusModulesRequiredForRefresh, [.cpu, .memory, .storage, .network, .gpu])

        settings.setMenuBarMetricPresentationMode(.off, for: .cpu)
        settings.setMenuBarStatusItem(.cpu, enabled: true)

        XCTAssertEqual(settings.menuBarMetricPresentationMode(for: .cpu), .chart)
    }

    func testMenuBarTriggerOffersOnlyTheFourCats() {
        XCTAssertEqual(
            MenuBarTriggerIconStyle.allCases.map(\.rawValue),
            ["cat_loaf", "cat_backview", "cat_stretch", "cat_paw_wash"]
        )
        XCTAssertEqual(
            MenuBarTriggerIconStyle.allCases.map { $0.title(appLanguage: .korean) },
            ["식빵 모찌", "뒷모습 살랑", "엉덩이 기지개", "솜방망이 세수"]
        )
        for language: SpillAppLanguage in [.english, .korean, .japanese] {
            let titles = MenuBarTriggerIconStyle.allCases.map { $0.title(appLanguage: language) }
            let subtitles = MenuBarTriggerIconStyle.allCases.map { $0.subtitle(appLanguage: language) }
            XCTAssertEqual(Set(titles + subtitles).count, 8, "\(language) names and describes every cat")
            XCTAssertFalse((titles + subtitles).contains { $0.isEmpty || $0.hasPrefix("trigger") })
        }
    }

    func testNewInstallDefaultsToTheMochiLoaf() {
        let defaults = makeDefaults()

        XCTAssertEqual(SpillSettings(defaults: defaults).menuBarTriggerIconStyle, .catLoaf)
        XCTAssertEqual(SpillSettings(defaults: defaults).menuBarTriggerIconStyle, .catLoaf)
    }

    func testReplacedCatsMoveToTheirSuccessors() {
        let successors: [(String, MenuBarTriggerIconStyle)] = [
            ("cat_sleeping", .catLoaf), ("cat_walking", .catStretch),
            ("cat_peeking", .catPawWash), ("cat_line", .catBackview),
        ]

        for (stored, successor) in successors {
            let defaults = makeDefaults()
            defaults.set(stored, forKey: "menuBarTriggerIconStyle")

            XCTAssertEqual(SpillSettings(defaults: defaults).menuBarTriggerIconStyle, successor, stored)
            XCTAssertEqual(defaults.string(forKey: "menuBarTriggerIconStyle"), successor.rawValue, stored)
            XCTAssertEqual(SpillSettings(defaults: defaults).menuBarTriggerIconStyle, successor, stored)
        }
    }

    func testEarlierAndUnknownTriggerValuesAreRewrittenToTheMochiLoaf() {
        let earlierValues: [Any] = [
            "spill", "drop_cat", "drop_bunny", "drop_fish",
            "kitten_cream", "kitten_cheese", "kitten_gray", "kitten_calico",
            "cat", "liquid", "symbolized_s", "bad-trigger", "", 42,
        ]

        for value in earlierValues {
            let defaults = makeDefaults()
            defaults.set(value, forKey: "menuBarTriggerIconStyle")

            XCTAssertEqual(SpillSettings(defaults: defaults).menuBarTriggerIconStyle, .catLoaf, "\(value)")
            XCTAssertEqual(defaults.string(forKey: "menuBarTriggerIconStyle"), "cat_loaf", "\(value)")
        }
    }

    func testChosenCatPersistsAcrossReload() {
        for style in MenuBarTriggerIconStyle.allCases {
            let defaults = makeDefaults()
            SpillSettings(defaults: defaults).menuBarTriggerIconStyle = style

            XCTAssertEqual(SpillSettings(defaults: defaults).menuBarTriggerIconStyle, style)
            XCTAssertEqual(defaults.string(forKey: "menuBarTriggerIconStyle"), style.rawValue)
        }
    }

    func testWindowActionShortcutsPersistAndResolveConflicts() {
        let defaults = makeDefaults()
        let settings = SpillSettings(defaults: defaults)

        settings.setWindowActionShortcut(.one, for: .leftHalf)
        settings.setWindowActionShortcut(.one, for: .rightHalf)
        settings.setWindowActionShortcut(.off, for: .restore)

        XCTAssertEqual(settings.shortcutKey(for: .leftHalf), .off)
        XCTAssertEqual(settings.shortcutKey(for: .rightHalf), .one)
        XCTAssertEqual(settings.shortcutKey(for: .restore), .off)
        XCTAssertEqual(
            defaults.stringArray(forKey: "windowActionShortcutKeys"),
            [
                "leftHalf=off",
                "rightHalf=one",
                "topHalf=upArrow",
                "bottomHalf=downArrow",
                "center=c",
                "maximize=returnKey",
                "topLeft=u",
                "topRight=i",
                "bottomLeft=j",
                "bottomRight=k",
                "previousDisplay=leftArrow",
                "nextDisplay=rightArrow",
                "restore=off"
            ]
        )

        let reloadedSettings = SpillSettings(defaults: defaults)
        XCTAssertEqual(reloadedSettings.shortcutKey(for: .leftHalf), .off)
        XCTAssertEqual(reloadedSettings.shortcutKey(for: .rightHalf), .one)
        XCTAssertEqual(reloadedSettings.shortcutKey(for: .restore), .off)
    }

    func testWindowActionShortcutsNormalizeUnknownAndDuplicateValues() {
        let defaults = makeDefaults()
        defaults.set(
            [
                "leftHalf=two",
                "rightHalf=two",
                "center=bad",
                "unknown=three"
            ],
            forKey: "windowActionShortcutKeys"
        )

        let settings = SpillSettings(defaults: defaults)

        XCTAssertEqual(settings.shortcutKey(for: .leftHalf), .two)
        XCTAssertEqual(settings.shortcutKey(for: .rightHalf), .off)
        XCTAssertEqual(settings.shortcutKey(for: .topHalf), .upArrow)
        XCTAssertEqual(settings.shortcutKey(for: .bottomHalf), .downArrow)
        XCTAssertEqual(settings.shortcutKey(for: .center), .c)
        XCTAssertEqual(settings.shortcutKey(for: .maximize), .returnKey)
        XCTAssertEqual(settings.shortcutKey(for: .topLeft), .u)
        XCTAssertEqual(settings.shortcutKey(for: .topRight), .i)
        XCTAssertEqual(settings.shortcutKey(for: .bottomLeft), .j)
        XCTAssertEqual(settings.shortcutKey(for: .bottomRight), .k)
        XCTAssertEqual(settings.shortcutKey(for: .previousDisplay), .leftArrow)
        XCTAssertEqual(settings.shortcutKey(for: .nextDisplay), .rightArrow)
    }

    func testLegacyWindowActionDefaultsMigrateToCommonShortcuts() {
        let defaults = makeDefaults()
        defaults.set(
            [
                "leftHalf=leftArrow",
                "rightHalf=rightArrow",
                "center=c",
                "maximize=returnKey",
                "topLeft=one",
                "topRight=two",
                "bottomLeft=three",
                "bottomRight=four",
                "nextDisplay=d",
                "restore=r"
            ],
            forKey: "windowActionShortcutKeys"
        )

        let settings = SpillSettings(defaults: defaults)

        XCTAssertEqual(settings.shortcutKey(for: .topHalf), .upArrow)
        XCTAssertEqual(settings.shortcutKey(for: .bottomHalf), .downArrow)
        XCTAssertEqual(settings.shortcutKey(for: .topLeft), .u)
        XCTAssertEqual(settings.shortcutKey(for: .topRight), .i)
        XCTAssertEqual(settings.shortcutKey(for: .bottomLeft), .j)
        XCTAssertEqual(settings.shortcutKey(for: .bottomRight), .k)
        XCTAssertEqual(settings.shortcutKey(for: .previousDisplay), .leftArrow)
        XCTAssertEqual(settings.shortcutKey(for: .nextDisplay), .rightArrow)
        XCTAssertEqual(settings.shortcutKey(for: .restore), .deleteKey)
    }

    func testPreviousWindowActionDefaultsMigrateToArrowOnlyMovementShortcuts() {
        let defaults = makeDefaults()
        defaults.set(
            [
                "leftHalf=leftArrow",
                "rightHalf=rightArrow",
                "center=c",
                "maximize=returnKey",
                "topLeft=u",
                "topRight=i",
                "bottomLeft=j",
                "bottomRight=k",
                "previousDisplay=leftArrow",
                "nextDisplay=rightArrow",
                "restore=deleteKey"
            ],
            forKey: "windowActionShortcutKeys"
        )

        let settings = SpillSettings(defaults: defaults)

        XCTAssertEqual(settings.shortcutKey(for: .leftHalf), .leftArrow)
        XCTAssertEqual(settings.shortcutKey(for: .rightHalf), .rightArrow)
        XCTAssertEqual(settings.shortcutKey(for: .topHalf), .upArrow)
        XCTAssertEqual(settings.shortcutKey(for: .bottomHalf), .downArrow)
        XCTAssertEqual(settings.shortcutKey(for: .topLeft), .u)
        XCTAssertEqual(settings.shortcutKey(for: .topRight), .i)
        XCTAssertEqual(settings.shortcutKey(for: .bottomLeft), .j)
        XCTAssertEqual(settings.shortcutKey(for: .bottomRight), .k)
        XCTAssertEqual(settings.shortcutKey(for: .previousDisplay), .leftArrow)
        XCTAssertEqual(settings.shortcutKey(for: .nextDisplay), .rightArrow)
        XCTAssertEqual(settings.shortcutKey(for: .restore), .deleteKey)
    }

    func testWindowActionShortcutConflictsAreScopedToModifierGroup() {
        let defaults = makeDefaults()
        let settings = SpillSettings(defaults: defaults)

        settings.setWindowActionShortcut(.leftArrow, for: .previousDisplay)

        XCTAssertEqual(settings.shortcutKey(for: .leftHalf), .leftArrow)
        XCTAssertEqual(settings.shortcutKey(for: .previousDisplay), .leftArrow)

        settings.setWindowActionShortcut(.leftArrow, for: .rightHalf)

        XCTAssertEqual(settings.shortcutKey(for: .leftHalf), .off)
        XCTAssertEqual(settings.shortcutKey(for: .rightHalf), .leftArrow)
        XCTAssertEqual(settings.shortcutKey(for: .previousDisplay), .leftArrow)
    }

    private func makeDefaults() -> UserDefaults {
        let suiteName = "SpillSettingsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

}
