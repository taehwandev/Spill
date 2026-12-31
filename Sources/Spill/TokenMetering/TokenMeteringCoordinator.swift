import AppKit
import Carbon.HIToolbox
import Combine

@MainActor
final class TokenMeteringCoordinator: NSObject {
    let usageStore: TokenUsageStore

    private let settings: SpillSettings
    private let cloudServiceStatusStore: CloudServiceStatusStore
    private let aiStatusStore: AIStatusStore
    private let bridgePort: UInt16
    private lazy var bridgeServer = TokenUsageBridgeServer(
        store: usageStore,
        port: bridgePort
    )
    private lazy var inboxMonitor = TokenUsageInboxMonitor(store: usageStore)
    // Limit readings arrive far more often than the collector's periodic pass
    // runs, and are a single small file, so they get their own event source
    // rather than waiting on a clock meant for re-scanning session archives.
    private lazy var limitInboxMonitor = TokenUsageLimitInboxMonitor()
    private lazy var collectorCoordinator = TokenUsageCollectorCoordinator(store: usageStore)
    private(set) lazy var historyImportCoordinator = TokenUsageHistoryImportCoordinator(store: usageStore)
    private lazy var dashboardLauncher = TokenMeteringDashboardLauncher()
    private(set) lazy var dashboardStore = TokenUsageDashboardStore(
        usageStore: usageStore,
        collectionCoordinator: collectorCoordinator,
        isPanelVisible: false
    )
    private var dashboardWindowController: TokenMeteringDashboardWindowController?
    var isFallbackDashboardVisible: Bool { dashboardWindowController?.isVisible == true }
    private var privateUsageUploadTask: Task<Void, Never>?
    private var isDashboardLaunchInProgress = false
    private var isSmokeTest = false
    private var isSpillPanelVisible = false
    private struct MenuBarRead: Equatable {
        let revision: UInt64
        let start: Date
        let end: Date
        let tools: Set<TokenUsageAITool>
        let scope: TokenUsageInputScope
    }
    private var menuBarRead: MenuBarRead?
    private var lastMenuBarTokenCollectionAt: Date?
    private var menuBarTokenRefreshGeneration = 0
    private var usageEventsDidChange: (@MainActor () -> Void)?
    private var cancellables = Set<AnyCancellable>()
    private var visibleAIToolsSyncTask: Task<Void, Never>?
    private var visibleAITools: Set<TokenUsageAITool>?
    private var enabledStatusKinds: Set<LocalAIToolKind>?
    private var isClaudeLimitMonitorStarted = false
    private var hasStarted = false
    private var isStopped = false

    private(set) var menuBarTokenTotal = 0
    private(set) var menuBarAllTimeTokenTotal = 0

    init(
        settings: SpillSettings,
        cloudServiceStatusStore: CloudServiceStatusStore,
        aiStatusStore: AIStatusStore = AIStatusStore(),
        usageStore: TokenUsageStore = TokenUsageStoreEnvironment.store() ?? TokenUsageStore.live(),
        bridgePort: UInt16 = TokenMeteringCoordinator.makeTokenUsageBridgePort()
    ) {
        self.settings = settings
        self.cloudServiceStatusStore = cloudServiceStatusStore
        self.aiStatusStore = aiStatusStore
        self.usageStore = usageStore
        self.bridgePort = bridgePort
        super.init()
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
        NSAppleEventManager.shared().removeEventHandler(
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }
}

extension TokenMeteringCoordinator {
    func start(
        isSmokeTest: Bool,
        usageEventsDidChange: @escaping @MainActor () -> Void
    ) {
        hasStarted = true
        isStopped = false
        self.isSmokeTest = isSmokeTest
        self.usageEventsDidChange = usageEventsDidChange
        if !isSmokeTest {
            TokenMeteringSetupInstaller.refreshInstalledFilesIfPresent()
        }
        syncVisibleAITools()
        observeUsageEvents()
        observeAIToolVisibility()
        observeAIWidgetEnabled()
        inboxMonitor.start()
        // The importers rescan session archives, which is only worth doing at launch for
        // someone watching the AI widget. Otherwise the panel, the dashboard and the widget
        // being turned on each request their own pass, and queued hook events still arrive
        // through the inbox monitor above.
        if shouldRefreshMenuBarTokenTotal {
            requestCollection(reason: "app_launch")
        }
        configureBridge()
        registerPrivateUsageConnectionURLHandler()
        observePrivateUsageUploadOpportunities()
        schedulePrivateUsageUploadIfNeeded()
    }

    func stop() {
        guard hasStarted, !isStopped else {
            return
        }
        isStopped = true
        inboxMonitor.stop()
        if isClaudeLimitMonitorStarted {
            limitInboxMonitor.stop()
            isClaudeLimitMonitorStarted = false
        }
        collectorCoordinator.stop()
        bridgeServer.stop()
        historyImportCoordinator.cancelImport()
        aiStatusStore.cancelRefresh()
        visibleAIToolsSyncTask?.cancel()
        visibleAIToolsSyncTask = nil
        privateUsageUploadTask?.cancel()
        privateUsageUploadTask = nil
        cancellables.removeAll()
        DistributedNotificationCenter.default().removeObserver(
            self,
            name: TokenUsageStore.distributedEventsDidChangeNotification,
            object: nil
        )
        NSAppleEventManager.shared().removeEventHandler(
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    func setSpillPanelVisible(_ isVisible: Bool) {
        isSpillPanelVisible = isVisible
        dashboardStore.setPanelVisible(isVisible)
    }

    func requestCollection(reason: String) {
        if isSmokeTest,
           ProcessInfo.processInfo.environment["SPILL_SMOKE_ENABLE_TOKEN_COLLECTORS"] != "1" {
            return
        }

        collectorCoordinator.requestCollection(reason: reason)
    }

    func preparePrivateUsageUpload() async {
        if isSmokeTest,
           ProcessInfo.processInfo.environment["SPILL_SMOKE_ENABLE_TOKEN_COLLECTORS"] != "1" {
            return
        }

        await collectorCoordinator.requestCollectionAndWait(reason: "private_usage_upload")
    }

    func refreshPanelSummary() {
        syncVisibleAITools()
        dashboardStore.refreshPanelSummary()
    }
}

extension TokenMeteringCoordinator {
    /// Fire-and-forget wrapper for call sites (app launch, menu bar open, etc.) that don't
    /// need to wait for the result. See `refreshMenuBarTokenTotalAsync` for why the actual
    /// database read must never run synchronously on the calling thread.
    func refreshMenuBarTokenTotal(now: Date = Date(), force: Bool = false) {
        Task { [weak self] in
            guard await self?.refreshMenuBarTokenTotalAsync(now: now, force: force) == true else {
                return
            }
            self?.usageEventsDidChange?()
        }
    }

    /// `openDatabase()` runs the full one-time migration chain (including
    /// `removeTimeWindowDuplicateEvents`, an O(n²)-ish self-join DELETE) the first time a
    /// process opens the database. On an install that accumulated many events between app
    /// launches, that migration alone can take seconds. This coordinator is `@MainActor`,
    /// but `applicationDidFinishLaunching` calling this synchronously blocked the main
    /// thread for the entire migration — confirmed in production as a multi-second app
    /// hang at launch. `usageStore` is `@unchecked Sendable` and already internally
    /// thread-safe (NSLock-guarded), so the blocking read is safe to run off the main
    /// actor; only the final property writes need to land back on it.
    @discardableResult
    func refreshMenuBarTokenTotalAsync(now: Date = Date(), force: Bool = false) async -> Bool {
        let calendar = Calendar.autoupdatingCurrent
        let dayStart = calendar.startOfDay(for: now)
        guard force || shouldRefreshMenuBarTokenTotal else {
            return false
        }
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? now
        let visibleTools = visibleAITools ?? TokenUsageDashboardToolVisibility.visibleTools(
            hiddenTools: settings.hiddenTokenUsageAITools
        )
        let inputScope = settings.tokenUsageInputScope
        let usageStore = usageStore
        // A forced refresh can also be an overlapping launch or display-mode
        // request. Both display modes are already part of the same result.
        let read = MenuBarRead(
            revision: usageStore.dashboardDataRevision, start: dayStart, end: dayEnd,
            tools: visibleTools, scope: inputScope
        )
        guard menuBarRead != read else { return false }
        menuBarRead = read
        menuBarTokenRefreshGeneration &+= 1
        let refreshGeneration = menuBarTokenRefreshGeneration
        let totals = await Task.detached(priority: .utility) {
            usageStore.menuBarTokenTotals(
                startingAt: dayStart,
                endingBefore: dayEnd,
                inputScope: inputScope,
                visibleTools: visibleTools
            )
        }.value

        guard menuBarTokenRefreshGeneration == refreshGeneration else {
            return false
        }
        guard let totals else {
            menuBarRead = nil
            return false
        }

        menuBarTokenTotal = totals.dailyTokens
        menuBarAllTimeTokenTotal = totals.allTimeTokens
        return true
    }

    func requestMenuBarTokenUsageCollectionIfNeeded(now: Date = Date()) {
        guard shouldRefreshMenuBarTokenTotal else {
            return
        }

        if let lastMenuBarTokenCollectionAt,
           now.timeIntervalSince(lastMenuBarTokenCollectionAt)
            < TokenMeteringRefreshPolicy.periodicFallbackInterval {
            return
        }

        lastMenuBarTokenCollectionAt = now
        requestCollection(reason: "menu_bar_status")
    }

    var menuBarServerHealth: CloudServiceHealth? {
        guard let snapshot = cloudServiceStatusStore.snapshot else {
            return nil
        }

        let installedTools = TokenMeteringToolAvailability.installedTools(
            from: aiStatusStore.statuses
        )
        let dashboardToolStatuses = installedTools.compactMap { tool in
            CloudServiceStatusPresentation.serviceStatus(for: tool, in: snapshot)
        }
        guard !dashboardToolStatuses.isEmpty else {
            return nil
        }

        return CloudServiceStatusPresentation.aggregateHealth(for: dashboardToolStatuses)
    }
}

extension TokenMeteringCoordinator {
    func openDashboard(
        deferLaunch: Bool,
        refreshStatusItem: @escaping @MainActor () -> Void,
        showPreferences: @escaping @MainActor (_ source: String, _ selectedTab: String?) -> Void
    ) {
        let launch = { [weak self] in
            self?.openDashboardProcessOrFallback(
                refreshStatusItem: refreshStatusItem,
                showPreferences: showPreferences
            )
        }

        if deferLaunch {
            Task { @MainActor in
                launch()
            }
        } else {
            launch()
        }
    }

    private static func makeTokenUsageBridgePort() -> UInt16 {
        let environment = ProcessInfo.processInfo.environment
        guard environment["SPILL_SMOKE_TEST"] == "1",
              let rawPort = environment["SPILL_TOKEN_USAGE_BRIDGE_PORT"],
              let port = UInt16(rawPort)
        else {
            return TokenUsageBridgeServer.defaultPort
        }

        return port
    }

    /// Whether anything is showing AI usage right now (the menu bar widget or the open panel).
    /// While nothing is, per-event recomputation and the launch-time archive scan are skipped.
    var shouldRefreshMenuBarTokenTotal: Bool {
        isSpillPanelVisible || settings.enabledMenuBarStatusItems.contains(.ai)
    }

    private var isBridgeEnabled: Bool {
        guard ProcessInfo.processInfo.environment["SPILL_TOKEN_USAGE_BRIDGE_DISABLED"] != "1" else {
            return false
        }

        return isSmokeTest
    }

    private func configureBridge() {
        guard isBridgeEnabled else {
            bridgeServer.stop()
            return
        }

        do {
            try bridgeServer.start()
        } catch {
            // The native app dashboard reads the app-owned store directly.
            return
        }
    }
}

extension TokenMeteringCoordinator {
    private func observeUsageEvents() {
        NotificationCenter.default.publisher(
            for: TokenUsageStore.eventsDidChangeNotification,
            object: usageStore
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _ in
            self?.refreshMenuBarTokenTotalIfShown()
        }
        .store(in: &cancellables)

        settings.$tokenUsageInputScope
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshMenuBarTokenTotalIfShown()
            }
            .store(in: &cancellables)

        settings.$appLanguage
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] language in
                self?.dashboardStore.setLanguage(.current(appLanguage: language))
            }
            .store(in: &cancellables)

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(tokenUsageEventsDidChangeFromDistributedNotification(_:)),
            name: TokenUsageStore.distributedEventsDidChangeNotification,
            object: nil
        )
    }

    /// Every usage event (each agent turn) lands here, and the total only feeds the menu bar
    /// widget and the open panel. With neither showing it, recomputing it per event is a
    /// database read nobody sees; turning the widget on refreshes it then.
    private func refreshMenuBarTokenTotalIfShown() {
        guard shouldRefreshMenuBarTokenTotal else {
            return
        }
        refreshMenuBarTokenTotal(force: true)
    }

    /// Without the AI widget nothing asks for the collectors' periodic pass, so turning it on
    /// has to catch up on what accumulated while it was off.
    private func observeAIWidgetEnabled() {
        settings.$enabledMenuBarStatusItems
            .map { $0.contains(.ai) }
            .removeDuplicates()
            .dropFirst()
            .filter { $0 }
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refreshMenuBarTokenTotal(force: true)
                self?.requestCollection(reason: "manual_refresh")
            }
            .store(in: &cancellables)
    }

    private func observeAIToolVisibility() {
        settings.$hiddenTokenUsageAITools
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.scheduleVisibleAIToolsSync()
            }
            .store(in: &cancellables)

        settings.$hiddenLocalAIToolKinds
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.scheduleVisibleAIToolsSync()
            }
            .store(in: &cancellables)

    }

    private func observePrivateUsageUploadOpportunities() {
        guard !isSmokeTest else {
            return
        }

        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.schedulePrivateUsageUploadIfNeeded()
            }
            .store(in: &cancellables)

        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.schedulePrivateUsageUploadIfNeeded()
            }
            .store(in: &cancellables)
    }

    private func scheduleVisibleAIToolsSync() {
        visibleAIToolsSyncTask?.cancel()
        visibleAIToolsSyncTask = Task { @MainActor [weak self] in
            await Task.yield()
            guard let self, !Task.isCancelled else {
                return
            }

            self.visibleAIToolsSyncTask = nil
            self.syncVisibleAITools()
        }
    }

    private func syncVisibleAITools() {
        let visibleTools = TokenUsageDashboardToolVisibility.visibleTools(
            hiddenTools: settings.hiddenTokenUsageAITools
        )
        let enabledKinds = TokenMeteringToolAvailability.supportedLocalToolKindSet
            .subtracting(settings.hiddenLocalAIToolKinds)
        if enabledStatusKinds != enabledKinds {
            enabledStatusKinds = enabledKinds
            aiStatusStore.setEnabledKinds(enabledKinds)
            aiStatusStore.refreshInBackground()
        }
        guard self.visibleAITools != visibleTools else {
            return
        }
        let newlyEnabledTools = visibleTools.subtracting(self.visibleAITools ?? visibleTools)
        self.visibleAITools = visibleTools
        collectorCoordinator.setEnabledTools(visibleTools)
        try? TokenUsageToolActivityPolicy.write(enabledTools: visibleTools, isSmokeTest: isSmokeTest)
        if visibleTools.contains(.claude), !isClaudeLimitMonitorStarted {
            limitInboxMonitor.start()
            isClaudeLimitMonitorStarted = true
        } else if !visibleTools.contains(.claude), isClaudeLimitMonitorStarted {
            limitInboxMonitor.stop()
            isClaudeLimitMonitorStarted = false
        }
        dashboardStore.setVisibleAITools(
            visibleTools
        )
        refreshMenuBarTokenTotal(force: true)
        if !newlyEnabledTools.isEmpty {
            requestCollection(reason: "manual_refresh")
        }
    }
}

extension TokenMeteringCoordinator {
    private func registerPrivateUsageConnectionURLHandler() {
        guard PrivateUsageUploadFeatureAvailability.isEnabledInCurrentBuild else {
            return
        }

        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handlePrivateUsageConnectionURLEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    @objc private func handlePrivateUsageConnectionURLEvent(
        _ event: NSAppleEventDescriptor,
        withReplyEvent replyEvent: NSAppleEventDescriptor
    ) {
        guard PrivateUsageUploadFeatureAvailability.isEnabledInCurrentBuild,
              let rawURL = event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.stringValue,
              let url = URL(string: rawURL),
              let connectionCode = PrivateUsageConnectionDeepLink.connectionCode(from: url)
        else {
            return
        }

        Task { @MainActor [weak self] in
            await self?.connectPrivateUsageFromDeepLink(connectionCode: connectionCode)
        }
    }

    private func connectPrivateUsageFromDeepLink(connectionCode: String) async {
        guard PrivateUsageUploadFeatureAvailability.isEnabledInCurrentBuild else {
            return
        }

        let environment = settings.privateUsageUploadEnvironment
        let coordinator = PrivateUsageUploadCoordinator.live(
            usageStore: usageStore,
            environment: environment
        )

        do {
            _ = try await coordinator.exchangeGrantCode(connectionCode)
            settings.privateUsageUploadEnabled = true
            PrivateUsageConnectionResultNotification.postSuccess(environment: environment)
            schedulePrivateUsageUploadIfNeeded()
        } catch {
            SpillCrashReporter.capturePrivateUsageUploadFailure(operation: .connectDeepLink, error: error)
            PrivateUsageConnectionResultNotification.postFailure(
                environment: environment,
                error: error
            )
        }
    }
}

extension TokenMeteringCoordinator {
    private func schedulePrivateUsageUploadIfNeeded() {
        guard !isSmokeTest else {
            return
        }
        guard PrivateUsageUploadFeatureAvailability.isEnabledInCurrentBuild else {
            privateUsageUploadTask?.cancel()
            privateUsageUploadTask = nil
            prunePrivateUsageEventChangesWhileUploadUnavailable()
            return
        }

        privateUsageUploadTask?.cancel()
        privateUsageUploadTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(nanoseconds: 2_000_000_000)
            } catch {
                return
            }

            guard let self else {
                return
            }

            let coordinator = PrivateUsageUploadCoordinator.live(
                usageStore: usageStore,
                environment: settings.privateUsageUploadEnvironment
            )
            let uploadNow = Date()
            guard coordinator.automaticUploadIsDue(
                isEnabled: settings.privateUsageUploadEnabled,
                now: uploadNow
            ) else {
                return
            }

            await preparePrivateUsageUpload()
            guard !Task.isCancelled else {
                return
            }

            _ = await coordinator.runAutomaticUploadIfNeeded(
                isEnabled: settings.privateUsageUploadEnabled,
                now: uploadNow
            )
        }
    }
}

extension TokenMeteringCoordinator {
    /// SQLite triggers record a private-usage change row for every event write even in builds
    /// without upload, where nothing ever consumes them. A later connection starts with a full
    /// resync, so only cursors of a connection saved by an earlier build need their rows kept,
    /// and minimumPrunableChangeID already honors those.
    private func prunePrivateUsageEventChangesWhileUploadUnavailable() {
        let usageStore = usageStore
        let stateStore = PrivateUsageUploadStateStore(environment: settings.privateUsageUploadEnvironment)
        Task.detached(priority: .utility) {
            usageStore.prunePrivateUsageEventChanges(
                throughChangeID: stateStore.minimumPrunableChangeID(including: .max)
            )
        }
    }
}

extension TokenMeteringCoordinator {
    @objc private func tokenUsageEventsDidChangeFromDistributedNotification(_ notification: Notification) {
        // The in-process events-did-change observer already forced a menu bar
        // refresh for changes this process wrote; only another process's change
        // needs a second read (and an aggregate-cache invalidation, because the
        // two processes share one database file).
        guard !TokenUsageStore.isOwnDistributedChangeEcho(notification) else {
            return
        }
        usageStore.noteDataChanged()
        refreshMenuBarTokenTotal(force: true)
    }

    private func openDashboardProcessOrFallback(
        refreshStatusItem: @escaping @MainActor () -> Void,
        showPreferences: @escaping @MainActor (_ source: String, _ selectedTab: String?) -> Void
    ) {
        guard !isDashboardLaunchInProgress else {
            if isSmokeTest {
                print("SPILL_TOKEN_DASHBOARD_LAUNCH_SMOKE_DUPLICATE_IGNORED")
            }
            return
        }

        isDashboardLaunchInProgress = true
        // With the AI widget off nothing has scanned the session archives since launch, so the
        // dashboard being opened is the moment to catch up.
        requestCollection(reason: "manual_refresh")
        dashboardLauncher.open(
            fallback: { [weak self] in
                self?.presentDashboardWindow(
                    refreshStatusItem: refreshStatusItem,
                    showPreferences: showPreferences
                )
            },
            completion: { [weak self] in
                self?.scheduleDashboardLaunchReset()
            }
        )
        scheduleDashboardLaunchReset(after: 2.0)
    }

    private func scheduleDashboardLaunchReset(after delay: TimeInterval = 0.75) {
        Task { @MainActor [weak self] in
            let nanoseconds = UInt64(delay * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanoseconds)
            self?.isDashboardLaunchInProgress = false
        }
    }

    private func presentDashboardWindow(
        refreshStatusItem: @escaping @MainActor () -> Void,
        showPreferences: @escaping @MainActor (_ source: String, _ selectedTab: String?) -> Void
    ) {
        refreshMenuBarTokenTotal(force: true)
        refreshStatusItem()
        dashboardWindowController(showPreferences: showPreferences).show()
    }

    private func dashboardWindowController(
        showPreferences: @escaping @MainActor (_ source: String, _ selectedTab: String?) -> Void
    ) -> TokenMeteringDashboardWindowController {
        if let dashboardWindowController {
            return dashboardWindowController
        }

        let controller = TokenMeteringDashboardWindowController(
            store: dashboardStore,
            cloudServiceStatusStore: cloudServiceStatusStore,
            aiStatusStore: aiStatusStore,
            settings: settings,
            refreshAction: { [weak self] in
                self?.requestCollection(reason: "dashboard_refresh")
            },
            manualRefreshAction: { [weak self] in
                self?.requestCollection(reason: "manual_refresh")
            },
            settingsAction: {
                showPreferences(
                    "token_dashboard",
                    TokenMeteringDashboardProcess.tokenMeteringPreferencesTab
                )
            },
            syncsVisibleAIToolsInView: false
        )
        dashboardWindowController = controller
        return controller
    }
}
