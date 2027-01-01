@preconcurrency import Foundation

private enum TokenUsageDashboardPreviewDataSource {
    static let onboardingEvents: [TokenUsageEvent] = []
}

private struct TokenUsageDashboardEventLoadScope {
    let events: [TokenUsageEvent]
    let cacheCoverageDateRange: TokenUsageDashboardSnapshot.DateRange
}

private struct TokenUsageDashboardCalendarMonthSummary {
    let monthStart: Date
    let dayTokenTotals: [String: TokenUsageInputScopeTotals]
}

@MainActor
final class TokenUsageDashboardStore: ObservableObject {
    @Published private(set) var snapshot = TokenUsageDashboardSnapshot.empty
    @Published private(set) var unfilteredSnapshot = TokenUsageDashboardSnapshot.empty
    @Published private(set) var panelSummary = TokenUsagePanelSummarySnapshot.empty
    @Published private(set) var liveUpdateMarker = TokenUsageLiveUpdateMarker.empty
    @Published private(set) var loadState: TokenUsageDashboardLoadState = .idle
    @Published private(set) var isOnboardingPreviewEnabled = false
    @Published private(set) var selectedTool: TokenUsageAITool?
    @Published private(set) var selectedPeriod: TokenUsageDashboardPeriod = .today
    @Published private(set) var selectedCalendarDayID: String?
    @Published private(set) var selectedProjectID: String?
    @Published private(set) var selectedSessionID: String?
    @Published private(set) var calendarMonthStart: Date?
    @Published private(set) var periodOffset = 0
    @Published private(set) var usageInputScope: TokenUsageInputScope = .includeCache
    @Published private(set) var snapshotInputScope: TokenUsageInputScope = .includeCache
    @Published private(set) var language: TokenMeteringLanguage = .current()
    @Published private(set) var lastError: String?
    @Published private(set) var isRefreshing = false
    /// The scope the published numbers were built for.
    @Published private(set) var appliedSelectionScope: TokenUsageDashboardSelectionScope?
    private var snapshotCache = TokenUsageDashboardSnapshotCache()
    private var hasPendingDataRefresh = false

    private let usageStore: TokenUsageStore
    private let notificationCenter: NotificationCenter
    private let distributedNotificationCenter: NotificationCenter
    private var events: [TokenUsageEvent] = []
    private var loadedEventsDateRange: TokenUsageDashboardSnapshot.DateRange?
    private var periodFilterTotals: [TokenUsageDashboardPeriod: TokenUsageInputScopeTotals] = [:]
    private var availableDateBounds = TokenUsageDashboardDateBounds.empty
    private var cachedSnapshotContext: TokenUsageDashboardSnapshotBuildContext?
    private var cachedSnapshotContextKey: TokenUsageDashboardContextCacheKey?
    private var visibleAITools: Set<TokenUsageAITool>?
    private var eventsDidChangeObserver: NSObjectProtocol?
    private var distributedEventsDidChangeObserver: NSObjectProtocol?
    private var calendarInvalidationObservers: [NSObjectProtocol] = []
    private var hasRebuiltSnapshot = false
    private var isRefreshingCalendarOnly = false
    private var appliedSnapshotDataRevision: UInt64?
    private var appliedUnfilteredScope: TokenUsageDashboardUnfilteredScope?
    /// The published selection without its Work Item focus. Its Work Item rows are the
    /// same array the screen already holds, so keeping it costs no second copy.
    private var workItemBase: TokenUsageDashboardWorkItemBase?
    private var workItemBaseKey: TokenUsageDashboardSnapshotCache.Key?
    /// The build that follows a Work Item clear, so arriving records cannot discard it.
    private var workItemClearGeneration: Int?
    /// Latches on the first external full-refresh request and never resets. A
    /// transient first SQL failure restores `loadState` to `.idle` so the
    /// refresh button can retry, but the dashboard surface that asked is still
    /// out there — change notifications must keep retrying the full snapshot
    /// for it rather than silently downgrading to panel-summary-only forever.
    private var hasRequestedFullSnapshot = false
    /// False while the dashboard window is closed, minimized, or fully covered;
    /// change notifications then defer the full SQL snapshot until it shows again.
    private var isSnapshotSurfaceVisible = true
    private var hasDeferredSnapshotRefresh = false
    private var clearLiveUpdateTask: Task<Void, Never>?
    private var scheduledRefreshTask: Task<Void, Never>?
    private let snapshotBuildQueue = DispatchQueue(label: "app.spill.token-dashboard.snapshot-build", qos: .userInitiated)
    private let snapshotBuildGate = TokenUsageDashboardSnapshotBuildGate()
    private let panelSummaryRefreshGate = TokenUsageDashboardSnapshotBuildGate()
    private var isPanelVisible: Bool
    private struct PanelRead: Equatable {
        let revision: UInt64
        let start: Date
        let end: Date?
        let tools: Set<TokenUsageAITool>?
        let advanced: Bool
        let language: TokenMeteringLanguage
    }
    private var panelRead: (key: PanelRead, generation: Int, pending: Bool)?

    init(
        usageStore: TokenUsageStore,
        collectionCoordinator: AnyObject? = nil,
        loadsInitialPanelSummary: Bool = true,
        isPanelVisible: Bool = true,
        notificationCenter: NotificationCenter = .default,
        distributedNotificationCenter: NotificationCenter = DistributedNotificationCenter.default()
    ) {
        self.usageStore = usageStore
        self.isPanelVisible = isPanelVisible
        self.notificationCenter = notificationCenter
        self.distributedNotificationCenter = distributedNotificationCenter
        eventsDidChangeObserver = notificationCenter.addObserver(
            forName: TokenUsageStore.eventsDidChangeNotification,
            object: usageStore,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.scheduleRefresh()
            }
        }
        distributedEventsDidChangeObserver = distributedNotificationCenter.addObserver(
            forName: TokenUsageStore.distributedEventsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self, weak usageStore] notification in
            // The posting process already handled this change through the
            // in-process notification above; reacting to its distributed echo
            // would run the same reads a second time.
            guard !TokenUsageStore.isOwnDistributedChangeEcho(notification) else {
                return
            }
            usageStore?.noteDataChanged()
            Task { @MainActor [weak self] in
                self?.scheduleRefresh()
            }
        }
        let calendarInvalidationNames: [Notification.Name] = [
            .NSCalendarDayChanged,
            .NSSystemClockDidChange,
            .NSSystemTimeZoneDidChange
        ]
        calendarInvalidationObservers = calendarInvalidationNames.map { name in
            notificationCenter.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.scheduleRefresh(trackLiveUpdates: false)
                }
            }
        }
        if loadsInitialPanelSummary {
            refreshPanelSummary()
        }
    }

    var hasDashboardEvents: Bool {
        let showAdvancedTools = SpillSettings.shared.tokenUsageShowAdvancedTools
        let dashboardFilterTools = TokenUsageDashboardToolVisibility.dashboardFilterTools(
            visibleTools: visibleAITools,
            showAdvancedTools: showAdvancedTools
        )
        let hasLoadedDashboardEvents = displayEvents(for: events).contains { event in
            (showAdvancedTools || event.aiTool.isDashboardTool)
                && (dashboardFilterTools?.contains(event.aiTool) ?? true)
        }
        if isOnboardingPreviewEnabled {
            return hasLoadedDashboardEvents
        }
        let hasKnownDashboardHistory = availableDateBounds.earliest != nil
            || periodFilterTotals.values.contains { $0.includeCache > 0 }
        return panelSummary.eventCount > 0 || hasLoadedDashboardEvents || hasKnownDashboardHistory
    }

    var isDashboardRefreshInProgress: Bool {
        loadState == .loading || isRefreshing
    }

    deinit {
        if let eventsDidChangeObserver {
            notificationCenter.removeObserver(eventsDidChangeObserver)
        }
        if let distributedEventsDidChangeObserver {
            distributedNotificationCenter.removeObserver(distributedEventsDidChangeObserver)
        }
        calendarInvalidationObservers.forEach(notificationCenter.removeObserver)
        clearLiveUpdateTask?.cancel()
        scheduledRefreshTask?.cancel()
    }
}

extension TokenUsageDashboardStore {
    var restorationFilters: DashboardRestoredFilters {
        DashboardRestoredFilters(tool: selectedTool?.rawValue, period: selectedPeriod.rawValue,
            offset: periodOffset, day: selectedCalendarDayID, project: selectedProjectID,
            session: selectedSessionID, month: calendarMonthStart)
    }

    func restoreFilters(_ filters: DashboardRestoredFilters) {
        selectedTool = filters.tool.flatMap(TokenUsageAITool.init(rawValue:))
        selectedPeriod = TokenUsageDashboardPeriod(rawValue: filters.period) ?? .today
        periodOffset = min(0, max(-1200, filters.offset))
        selectedCalendarDayID = filters.day
        selectedProjectID = filters.project
        selectedSessionID = filters.session
        calendarMonthStart = filters.month
    }

    func refresh(trackLiveUpdates: Bool = true, refreshesPanelSummary: Bool = true) {
        isRefreshingCalendarOnly = false
        hasRequestedFullSnapshot = true
        scheduledRefreshTask?.cancel()
        scheduledRefreshTask = nil
        snapshotBuildGate.next()
        if refreshesPanelSummary {
            panelSummaryRefreshGate.next()
        }
        let previousEvents = events
        let shouldTrackLiveUpdates = trackLiveUpdates && (
            hasRebuiltSnapshot || (previousEvents.isEmpty && panelSummary.eventCount == 0)
        )
        let request = snapshotBuildRequest()
        let requestDataRevision = usageStore.dashboardDataRevision
        let loadedEventScope = loadEvents(for: request)
        events = loadedEventScope.events
        loadedEventsDateRange = loadedEventScope.cacheCoverageDateRange
        let nextPeriodFilterTotals = loadPeriodFilterTotals(for: request)
        let panelSummary = refreshesPanelSummary ? loadPanelSummary(for: request) : nil
        rebuildSnapshot(
            trackLiveUpdates: shouldTrackLiveUpdates,
            previousEvents: previousEvents,
            periodFilterTotals: nextPeriodFilterTotals,
            panelSummary: panelSummary,
            dataRevision: requestDataRevision
        )
    }
}

extension TokenUsageDashboardStore {
    func refreshAsync(
        trackLiveUpdates: Bool = true,
        refreshesPanelSummary: Bool = true,
        reusesLoadedEvents: Bool = false,
        reusesPeriodFilterTotals: Bool = false
    ) {
        isRefreshingCalendarOnly = false
        hasRequestedFullSnapshot = true
        scheduledRefreshTask?.cancel()
        scheduledRefreshTask = nil
        let generation = snapshotBuildGate.next()
        let panelSummaryGeneration = refreshesPanelSummary ? panelSummaryRefreshGate.next() : nil
        let previousEvents = events
        let previousSnapshot = snapshot
        let previousUnfilteredSnapshot = unfilteredSnapshot
        let cachedEvents = reusesLoadedEvents ? events : []
        let cachedEventsDateRange = reusesLoadedEvents ? loadedEventsDateRange : nil
        let cachedPeriodFilterTotals = reusesPeriodFilterTotals ? periodFilterTotals : [:]
        let cachedContext = cachedSnapshotContext
        let cachedContextKey = cachedSnapshotContextKey
        let shouldTrackLiveUpdates = trackLiveUpdates && !isOnboardingPreviewEnabled && (
            hasRebuiltSnapshot || (previousEvents.isEmpty && panelSummary.eventCount == 0)
        )
        let request = snapshotBuildRequest()
        let readDataRevision = usageStore.dashboardDataRevision
        let requestDataRevision = reusesLoadedEvents ? nil : readDataRevision
        let unfilteredScope = TokenUsageDashboardUnfilteredScope(request: request, dataRevision: requestDataRevision)
        let reusableUnfiltered: TokenUsageDashboardSnapshot? = {
            guard request.selectedTool != nil || request.selectedProjectID != nil, let unfilteredScope,
                  appliedUnfilteredScope?.admitsReuse(for: unfilteredScope) == true
            else { return nil }
            return unfilteredSnapshot
        }()
        let usesPreviewDataSource = isOnboardingPreviewEnabled
        let usageStore = usageStore
        let snapshotBuildGate = snapshotBuildGate
        let isAlreadyLoaded = loadState == .loaded
        if !isAlreadyLoaded {
            loadState = usesPreviewDataSource ? .previewingEmpty : .loading
        }
        isRefreshing = true

        if !reusesLoadedEvents {
            hasPendingDataRefresh = false
        }

        snapshotBuildQueue.async { [weak self] in
            guard snapshotBuildGate.isCurrent(generation) else {
                return
            }

            let loadedEvents: [TokenUsageEvent]
            let loadedEventsCacheCoverageRange: TokenUsageDashboardSnapshot.DateRange?
            let snapshotOutput: TokenUsageDashboardSnapshotBuildOutput
            let periodFilterTotals: [TokenUsageDashboardPeriod: TokenUsageInputScopeTotals]
            let panelSummary: TokenUsagePanelSummarySnapshot?
            let dateBounds: TokenUsageDashboardDateBounds
            let inputScope: TokenUsageInputScope
            let builtFromSQL: Bool
            let nextWorkItemBase: TokenUsageDashboardSnapshotPair?
            // The SQL build reads dateBounds, the period chips, the panel summary, and both
            // snapshot halves on one shared transaction, so none of them can reflect a different
            // DB commit point than the snapshot body. Only the onboarding preview builds from events.
            if !usesPreviewDataSource {
                guard let sqlResult = Self.buildSnapshotOutputFromSQL(
                    usageStore: usageStore,
                    request: request,
                    loadsPeriodFilterTotals: true,
                    cachedPeriodFilterTotals: cachedPeriodFilterTotals,
                    loadsPanelSummary: refreshesPanelSummary,
                    reusableUnfiltered: reusableUnfiltered
                ) else {
                    DispatchQueue.main.async { [weak self] in
                        self?.restoreStateAfterFailedSQLBuild(generation: generation, resetLoadState: true)
                    }
                    return
                }
                loadedEvents = []
                loadedEventsCacheCoverageRange = nil
                snapshotOutput = sqlResult.output
                periodFilterTotals = sqlResult.periodFilterTotals
                panelSummary = sqlResult.panelSummary
                dateBounds = sqlResult.dateBounds
                inputScope = request.inputScope
                builtFromSQL = true
                nextWorkItemBase = sqlResult.workItemBase
            } else {
                let resolvedPeriodFilterTotals = cachedPeriodFilterTotals.isEmpty
                    ? Self.loadPeriodFilterTotals(from: usageStore, for: request)
                    : cachedPeriodFilterTotals
                guard snapshotBuildGate.isCurrent(generation) else {
                    return
                }

                let loadedPanelSummary = refreshesPanelSummary ? Self.loadPanelSummary(from: usageStore, for: request) : nil
                let loadedDateBounds = Self.loadDateBounds(from: usageStore, for: request)
                let buildRequest = request.replacingAvailableDateBounds(loadedDateBounds)
                guard snapshotBuildGate.isCurrent(generation) else {
                    return
                }

                let loadedEventScope = Self.loadEvents(
                    from: usageStore,
                    for: request,
                    cachedEvents: cachedEvents,
                    cachedDateRange: cachedEventsDateRange
                )
                guard snapshotBuildGate.isCurrent(generation) else {
                    return
                }
                loadedEvents = loadedEventScope.events
                loadedEventsCacheCoverageRange = loadedEventScope.cacheCoverageDateRange

                let calendarMonthSummary = Self.loadCalendarMonthSummary(from: usageStore, for: buildRequest)
                guard snapshotBuildGate.isCurrent(generation) else {
                    return
                }

                let displayEvents = usesPreviewDataSource ? TokenUsageDashboardPreviewDataSource.onboardingEvents : loadedEvents
                snapshotOutput = Self.buildSnapshotOutput(
                    events: displayEvents,
                    request: buildRequest,
                    periodFilterTotals: resolvedPeriodFilterTotals,
                    calendarDayTotals: calendarMonthSummary.dayTokenTotals,
                    cachedContext: cachedContext,
                    cachedContextKey: cachedContextKey
                )
                periodFilterTotals = resolvedPeriodFilterTotals
                panelSummary = loadedPanelSummary
                dateBounds = loadedDateBounds
                inputScope = buildRequest.inputScope
                builtFromSQL = false
                nextWorkItemBase = nil
            }

            DispatchQueue.main.async { [weak self] in
                guard let self, self.snapshotBuildGate.isCurrent(generation) else {
                    return
                }

                let appliedPanelSummary: TokenUsagePanelSummarySnapshot?
                if let panelSummaryGeneration,
                   !self.panelSummaryRefreshGate.isCurrent(panelSummaryGeneration) {
                    appliedPanelSummary = nil
                } else {
                    appliedPanelSummary = panelSummary
                }

                self.applySnapshotPair(
                    snapshotOutput.snapshotPair,
                    request: request,
                    loadedEvents: loadedEvents,
                    inputScope: inputScope,
                    trackLiveUpdates: shouldTrackLiveUpdates,
                    previousEvents: previousEvents,
                    previousSnapshot: previousSnapshot,
                    previousUnfilteredSnapshot: previousUnfilteredSnapshot,
                    loadedEventsDateRange: loadedEventsCacheCoverageRange,
                    periodFilterTotals: periodFilterTotals,
                    panelSummary: appliedPanelSummary,
                    availableDateBounds: dateBounds,
                    snapshotContext: snapshotOutput.context,
                    snapshotContextKey: snapshotOutput.contextKey,
                    dataRevision: requestDataRevision,
                    unfilteredScope: builtFromSQL ? unfilteredScope : nil,
                    workItemBase: nextWorkItemBase.map {
                        TokenUsageDashboardWorkItemBase(pair: $0, dataRevision: readDataRevision)
                    }
                )
            }
        }
    }
}

extension TokenUsageDashboardStore {
    func refreshAsyncIfIdle(trackLiveUpdates: Bool = true, refreshesPanelSummary: Bool = true) {
        guard loadState == .idle, !isRefreshing else {
            return
        }
        refreshAsync(trackLiveUpdates: trackLiveUpdates, refreshesPanelSummary: refreshesPanelSummary)
    }

    /// Restores the pre-refresh transient state when a background SQL build bails out (returns
    /// nil, i.e. "couldn't read right now") instead of producing a snapshot. Without this, a
    /// transient DB failure leaves `isRefreshing` stuck true -- disabling the refresh button and
    /// permanently guarding off refreshAsyncIfIdle -- because only applySnapshotPair clears it.
    /// The last-known-good snapshot is deliberately left untouched. The generation guard makes a
    /// stale bail-out a no-op: if a newer refresh has already started, restoring here would stomp
    /// its in-flight `isRefreshing = true`. `resetLoadState` is true only for the refresh path
    /// that set `loadState = .loading`; when true and still loading, it falls back to `.loaded`
    /// if a snapshot was ever built, otherwise `.idle` so refreshAsyncIfIdle can retry.
    private func restoreStateAfterFailedSQLBuild(generation: Int, resetLoadState: Bool) {
        guard snapshotBuildGate.isCurrent(generation) else {
            return
        }
        isRefreshing = false
        isRefreshingCalendarOnly = false
        if resetLoadState, loadState == .loading {
            loadState = hasRebuiltSnapshot ? .loaded : .idle
        }
        schedulePendingDataRefresh()
    }

    private func schedulePendingDataRefresh() {
        guard hasPendingDataRefresh else { return }
        hasPendingDataRefresh = false
        scheduleRefresh()
    }

    func setPanelVisible(_ visible: Bool) {
        guard isPanelVisible != visible else { return }
        isPanelVisible = visible
        if visible {
            refreshPanelSummary()
        } else if let read = panelRead, read.pending,
                  panelSummaryRefreshGate.isCurrent(read.generation) {
            panelSummaryRefreshGate.next()
        }
    }

    func refreshPanelSummary() {
        guard isPanelVisible else { return }
        let request = snapshotBuildRequest()
        let usageStore = usageStore
        let start = request.calendar.startOfDay(for: request.now)
        let key = PanelRead(
            revision: usageStore.dashboardDataRevision, start: start,
            end: request.calendar.date(byAdding: .day, value: 1, to: start),
            tools: request.visibleAITools, advanced: request.showAdvancedTools, language: request.language
        )
        let gate = panelSummaryRefreshGate
        // A full dashboard refresh advances this same generation. Never reuse
        // a panel result after another writer replaced the displayed summary.
        if let read = panelRead, read.key == key, gate.isCurrent(read.generation) { return }
        let generation = gate.next()
        panelRead = (key, generation, true)

        snapshotBuildQueue.async { [weak self] in
            guard gate.isCurrent(generation) else { return }
            let panelSummary = Self.loadPanelSummaryIfAvailable(from: usageStore, for: request)

            DispatchQueue.main.async { [weak self] in
                guard let self, self.panelSummaryRefreshGate.isCurrent(generation) else {
                    return
                }

                guard let panelSummary else {
                    self.panelRead = nil
                    return
                }

                self.panelRead?.pending = false
                if self.panelSummary != panelSummary {
                    self.panelSummary = panelSummary
                }
                if self.lastError != nil {
                    self.lastError = nil
                }
            }
        }
    }

    private func scheduleRefresh(trackLiveUpdates: Bool = true) {
        guard isPanelVisible || hasSnapshotConsumer else { return }
        scheduledRefreshTask?.cancel()
        scheduledRefreshTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(nanoseconds: 250_000_000)
            } catch {
                return
            }
            guard !Task.isCancelled, let self else {
                return
            }
            // The main process holds this store only for the panel summary
            // until a dashboard surface performs its first full load.
            // A store-change notification alone must not pay for a full SQL
            // snapshot build that nothing reads; once any full refresh has run
            // (dashboard helper or in-app fallback window), changes resume
            // rebuilding the snapshot as before.
            guard self.hasSnapshotConsumer else {
                self.refreshPanelSummary()
                return
            }
            guard self.isSnapshotSurfaceVisible else {
                self.hasDeferredSnapshotRefresh = true
                self.refreshPanelSummary()
                return
            }
            // Data that keeps arriving must not restart the build a new selection is
            // waiting for, or a long history never catches up; run it afterwards.
            let isFinishingClear = self.workItemClearGeneration.map(self.snapshotBuildGate.isCurrent) ?? false
            guard !((self.isAwaitingSelection || isFinishingClear) && self.isRefreshing) else {
                self.hasPendingDataRefresh = true
                return
            }
            self.refreshAsync(trackLiveUpdates: trackLiveUpdates)
        }
    }

    func setSnapshotSurfaceVisible(_ isVisible: Bool) {
        guard isVisible != isSnapshotSurfaceVisible else {
            return
        }
        isSnapshotSurfaceVisible = isVisible
        if isVisible, hasDeferredSnapshotRefresh {
            hasDeferredSnapshotRefresh = false
            scheduleRefresh(trackLiveUpdates: false)
        }
    }

    /// True once any caller has requested a full snapshot load, which is the
    /// signal that a dashboard surface exists and change notifications should
    /// rebuild the snapshot rather than only the panel summary. The latched
    /// flag keeps this true across a transient first-load failure, whose
    /// recovery path resets `loadState` back to `.idle`.
    private var hasSnapshotConsumer: Bool {
        hasRequestedFullSnapshot || hasRebuiltSnapshot || loadState != .idle || isRefreshing
    }
}

extension TokenUsageDashboardStore {
    func rebuildSnapshot(
        trackLiveUpdates: Bool = false,
        previousEvents: [TokenUsageEvent]? = nil,
        periodFilterTotals nextPeriodFilterTotals: [TokenUsageDashboardPeriod: TokenUsageInputScopeTotals]? = nil,
        panelSummary: TokenUsagePanelSummarySnapshot? = nil,
        dataRevision: UInt64? = nil
    ) {
        snapshotBuildGate.next()
        if let nextPeriodFilterTotals {
            periodFilterTotals = nextPeriodFilterTotals
        }
        let previousSnapshot = snapshot
        let previousUnfilteredSnapshot = unfilteredSnapshot
        let displayEvents = displayEvents(for: events)
        let initialRequest = snapshotBuildRequest()
        let nextDateBounds = usageStore.dashboardDateBounds(
            dashboardToolsOnly: !initialRequest.showAdvancedTools,
            visibleTools: initialRequest.visibleAITools
        )
        let request = initialRequest.replacingAvailableDateBounds(nextDateBounds)
        let calendarMonthSummary = Self.loadCalendarMonthSummary(from: usageStore, for: request)
        let snapshotOutput = Self.buildSnapshotOutput(
            events: displayEvents,
            request: request,
            periodFilterTotals: periodFilterTotals,
            calendarDayTotals: calendarMonthSummary.dayTokenTotals,
            cachedContext: cachedSnapshotContext,
            cachedContextKey: cachedSnapshotContextKey
        )
        applySnapshotPair(
            snapshotOutput.snapshotPair,
            request: request,
            loadedEvents: events,
            inputScope: request.inputScope,
            trackLiveUpdates: trackLiveUpdates && !isOnboardingPreviewEnabled,
            previousEvents: previousEvents,
            previousSnapshot: previousSnapshot,
            previousUnfilteredSnapshot: previousUnfilteredSnapshot,
            loadedEventsDateRange: nil,
            periodFilterTotals: periodFilterTotals,
            panelSummary: panelSummary,
            availableDateBounds: nextDateBounds,
            snapshotContext: snapshotOutput.context,
            snapshotContextKey: snapshotOutput.contextKey,
            dataRevision: dataRevision
        )
    }
}

extension TokenUsageDashboardStore {
    @discardableResult
    private func rebuildSnapshotFromCurrentEventsAsync(
        trackLiveUpdates: Bool = false,
        previousEvents: [TokenUsageEvent]? = nil
    ) -> Int {
        isRefreshingCalendarOnly = false
        let generation = snapshotBuildGate.next()
        let currentEvents = events
        let currentEventsDateRange = loadedEventsDateRange
        let usesPreviewDataSource = isOnboardingPreviewEnabled
        let request = snapshotBuildRequest()
        let previousSnapshot = snapshot
        let previousUnfilteredSnapshot = unfilteredSnapshot
        let currentPeriodFilterTotals = periodFilterTotals
        let cachedContext = cachedSnapshotContext
        let cachedContextKey = cachedSnapshotContextKey
        let usageStore = usageStore
        let snapshotBuildGate = snapshotBuildGate
        let readDataRevision = usageStore.dashboardDataRevision
        let unfilteredScope = TokenUsageDashboardUnfilteredScope(request: request, dataRevision: readDataRevision)
        let reusableUnfiltered: TokenUsageDashboardSnapshot? = {
            guard request.selectedTool != nil || request.selectedProjectID != nil, let unfilteredScope,
                  appliedUnfilteredScope?.admitsReuse(for: unfilteredScope) == true
            else { return nil }
            return unfilteredSnapshot
        }()
        let currentBase = currentWorkItemBase(for: request)

        isRefreshing = true

        snapshotBuildQueue.async { [weak self] in
            guard snapshotBuildGate.isCurrent(generation) else {
                return
            }

            let snapshotOutput: TokenUsageDashboardSnapshotBuildOutput
            let appliedLoadedEvents: [TokenUsageEvent]
            let appliedLoadedEventsDateRange: TokenUsageDashboardSnapshot.DateRange?
            let dateBounds: TokenUsageDashboardDateBounds
            let inputScope: TokenUsageInputScope
            let nextWorkItemBase: TokenUsageDashboardSnapshotPair?
            if !usesPreviewDataSource, let currentBase, let sessionID = request.selectedSessionID,
               currentBase.filtered.sessions.contains(where: { $0.id == sessionID }) {
                guard let focused = Self.focusingWorkItem(
                    sessionID, in: currentBase.filtered, usageStore: usageStore, request: request
                ) else {
                    DispatchQueue.main.async { [weak self] in
                        self?.restoreStateAfterFailedSQLBuild(generation: generation, resetLoadState: false)
                    }
                    return
                }
                let isWholeSelection = request.selectedTool == nil && focused.selectedProjectID == nil
                snapshotOutput = TokenUsageDashboardSnapshotBuildOutput(
                    snapshotPair: TokenUsageDashboardSnapshotPair(
                        filtered: focused,
                        unfiltered: isWholeSelection ? focused : currentBase.unfiltered,
                        calendarMonthStart: currentBase.calendarMonthStart
                    ),
                    context: TokenUsageDashboardSnapshotBuildContext(
                        events: [], showAdvancedTools: request.showAdvancedTools, calendar: request.calendar
                    ),
                    contextKey: TokenUsageDashboardContextCacheKey(events: [], request: request)
                )
                appliedLoadedEvents = []
                appliedLoadedEventsDateRange = nil
                dateBounds = Self.loadDateBounds(from: usageStore, for: request)
                inputScope = request.inputScope
                nextWorkItemBase = currentBase
            } else if !usesPreviewDataSource {
                // The SQL build reads its own dateBounds on the shared transaction; this path adds
                // no period-total or panel-summary query, exactly as before (it publishes
                // periodFilterTotals: nil / panelSummary: nil below).
                guard let sqlResult = Self.buildSnapshotOutputFromSQL(
                    usageStore: usageStore,
                    request: request,
                    loadsPeriodFilterTotals: false,
                    cachedPeriodFilterTotals: [:],
                    loadsPanelSummary: false,
                    reusableUnfiltered: reusableUnfiltered
                ) else {
                    // This path set only isRefreshing (never loadState), so restore only that.
                    DispatchQueue.main.async { [weak self] in
                        self?.restoreStateAfterFailedSQLBuild(generation: generation, resetLoadState: false)
                    }
                    return
                }
                snapshotOutput = sqlResult.output
                appliedLoadedEvents = []
                appliedLoadedEventsDateRange = nil
                dateBounds = sqlResult.dateBounds
                inputScope = request.inputScope
                nextWorkItemBase = sqlResult.workItemBase
            } else {
                let loadedDateBounds = Self.loadDateBounds(from: usageStore, for: request)
                let buildRequest = request.replacingAvailableDateBounds(loadedDateBounds)
                guard snapshotBuildGate.isCurrent(generation) else {
                    return
                }
                // currentEvents is only a valid cache when it actually covers this request's
                // range; loadEvents' own cache-hit check (keyed on cachedDateRange) reuses it
                // when it does and transparently falls back to a real SQL load otherwise --
                // exactly the fallback needed when currentEvents is empty because the previous
                // refresh took the SQL-only path above.
                let loadedEventScope = Self.loadEvents(
                    from: usageStore,
                    for: request,
                    cachedEvents: currentEvents,
                    cachedDateRange: currentEventsDateRange
                )
                guard snapshotBuildGate.isCurrent(generation) else {
                    return
                }
                let loadedEvents = loadedEventScope.events
                let displayEvents = usesPreviewDataSource ? TokenUsageDashboardPreviewDataSource.onboardingEvents : loadedEvents
                let calendarMonthSummary = Self.loadCalendarMonthSummary(from: usageStore, for: buildRequest)
                guard snapshotBuildGate.isCurrent(generation) else {
                    return
                }
                snapshotOutput = Self.buildSnapshotOutput(
                    events: displayEvents,
                    request: buildRequest,
                    periodFilterTotals: currentPeriodFilterTotals,
                    calendarDayTotals: calendarMonthSummary.dayTokenTotals,
                    cachedContext: cachedContext,
                    cachedContextKey: cachedContextKey
                )
                appliedLoadedEvents = loadedEvents
                appliedLoadedEventsDateRange = loadedEventScope.cacheCoverageDateRange
                dateBounds = loadedDateBounds
                inputScope = buildRequest.inputScope
                nextWorkItemBase = nil
            }

            DispatchQueue.main.async { [weak self] in
                guard let self, self.snapshotBuildGate.isCurrent(generation) else {
                    return
                }

                self.applySnapshotPair(
                    snapshotOutput.snapshotPair,
                    request: request,
                    loadedEvents: appliedLoadedEvents,
                    inputScope: inputScope,
                    trackLiveUpdates: trackLiveUpdates && !self.isOnboardingPreviewEnabled,
                    previousEvents: previousEvents,
                    previousSnapshot: previousSnapshot,
                    previousUnfilteredSnapshot: previousUnfilteredSnapshot,
                    loadedEventsDateRange: appliedLoadedEventsDateRange,
                    periodFilterTotals: nil,
                    panelSummary: nil,
                    availableDateBounds: dateBounds,
                    snapshotContext: snapshotOutput.context,
                    snapshotContextKey: snapshotOutput.contextKey,
                    unfilteredScope: usesPreviewDataSource ? nil : unfilteredScope,
                    workItemBase: nextWorkItemBase.map {
                        TokenUsageDashboardWorkItemBase(pair: $0, dataRevision: readDataRevision)
                    }
                )
            }
        }
        return generation
    }
}

extension TokenUsageDashboardStore {
    private func applySnapshotPair(
        _ snapshotPair: TokenUsageDashboardSnapshotPair,
        request: TokenUsageDashboardBuildRequest,
        loadedEvents: [TokenUsageEvent],
        inputScope: TokenUsageInputScope,
        trackLiveUpdates: Bool,
        previousEvents: [TokenUsageEvent]?,
        previousSnapshot: TokenUsageDashboardSnapshot,
        previousUnfilteredSnapshot: TokenUsageDashboardSnapshot,
        loadedEventsDateRange nextLoadedEventsDateRange: TokenUsageDashboardSnapshot.DateRange?,
        periodFilterTotals nextPeriodFilterTotals: [TokenUsageDashboardPeriod: TokenUsageInputScopeTotals]?,
        panelSummary: TokenUsagePanelSummarySnapshot?,
        availableDateBounds nextAvailableDateBounds: TokenUsageDashboardDateBounds? = nil,
        snapshotContext nextSnapshotContext: TokenUsageDashboardSnapshotBuildContext? = nil,
        snapshotContextKey nextSnapshotContextKey: TokenUsageDashboardContextCacheKey? = nil,
        dataRevision: UInt64? = nil,
        unfilteredScope: TokenUsageDashboardUnfilteredScope? = nil,
        workItemBase nextWorkItemBase: TokenUsageDashboardWorkItemBase? = nil
    ) {
        events = loadedEvents
        if let dataRevision { appliedSnapshotDataRevision = dataRevision }
        // Paths that publish an unfiltered half without recording its scope must not leave a
        // stale scope behind: it would let a later tool switch reuse the wrong snapshot.
        appliedUnfilteredScope = unfilteredScope
        if let nextLoadedEventsDateRange {
            loadedEventsDateRange = nextLoadedEventsDateRange
        }
        if let nextPeriodFilterTotals {
            periodFilterTotals = nextPeriodFilterTotals
        }
        if let nextAvailableDateBounds {
            availableDateBounds = nextAvailableDateBounds
        }
        if let nextSnapshotContext, let nextSnapshotContextKey {
            cachedSnapshotContext = nextSnapshotContext
            cachedSnapshotContextKey = nextSnapshotContextKey
        }
        if calendarMonthStart != snapshotPair.calendarMonthStart {
            calendarMonthStart = snapshotPair.calendarMonthStart
        }
        let filteredSnapshot = snapshotPair.filtered
        if selectedProjectID != filteredSnapshot.selectedProjectID {
            selectedProjectID = filteredSnapshot.selectedProjectID
        }
        if selectedSessionID != filteredSnapshot.selectedSession?.id {
            selectedSessionID = filteredSnapshot.selectedSession?.id
        }
        if snapshotInputScope != inputScope {
            snapshotInputScope = inputScope
        }
        if snapshot != filteredSnapshot {
            snapshot = filteredSnapshot
        }
        if unfilteredSnapshot != snapshotPair.unfiltered {
            unfilteredSnapshot = snapshotPair.unfiltered
        }
        if let panelSummary, self.panelSummary != panelSummary {
            self.panelSummary = panelSummary
        }
        if lastError != nil {
            lastError = nil
        }
        let nextLoadState: TokenUsageDashboardLoadState = isOnboardingPreviewEnabled
            ? .previewingEmpty
            : .loaded
        if loadState != nextLoadState {
            loadState = nextLoadState
        }
        if isRefreshing {
            isRefreshing = false
        }
        if trackLiveUpdates, let previousEvents {
            publishLiveUpdates(
                previousEvents: previousEvents,
                nextEvents: events,
                previousSnapshot: previousSnapshot,
                nextSnapshot: filteredSnapshot,
                previousUnfilteredSnapshot: previousUnfilteredSnapshot,
                nextUnfilteredSnapshot: unfilteredSnapshot
            )
        }
        hasRebuiltSnapshot = true
        isRefreshingCalendarOnly = false
        recordAppliedScope(request: request, pair: snapshotPair)
        workItemBase = nextWorkItemBase
        workItemBaseKey = nextWorkItemBase.map { base in
            TokenUsageDashboardSnapshotCache.Key(
                scope: selectionScope, request: request, calendarMonthStart: base.pair.calendarMonthStart
            )
        }
        schedulePendingDataRefresh()
    }
}

extension TokenUsageDashboardStore {
    private func displayEvents(for loadedEvents: [TokenUsageEvent]) -> [TokenUsageEvent] {
        isOnboardingPreviewEnabled ? TokenUsageDashboardPreviewDataSource.onboardingEvents : loadedEvents
    }

    private func snapshotBuildRequest() -> TokenUsageDashboardBuildRequest {
        var calendar = Calendar.autoupdatingCurrent
        calendar.firstWeekday = 1
        let showAdvancedTools = SpillSettings.shared.tokenUsageShowAdvancedTools
        return TokenUsageDashboardBuildRequest(
            selectedTool: selectedTool,
            selectedPeriod: selectedPeriod,
            selectedCalendarDayID: selectedCalendarDayID,
            selectedProjectID: selectedProjectID,
            selectedSessionID: selectedSessionID,
            language: language,
            localAliases: SpillSettings.shared.tokenUsageLocalAliases,
            showAdvancedTools: showAdvancedTools,
            visibleAITools: TokenUsageDashboardToolVisibility.dashboardFilterTools(
                visibleTools: visibleAITools,
                showAdvancedTools: showAdvancedTools
            ),
            now: Date(),
            proposedCalendarMonthStart: calendarMonthStart,
            calendar: calendar,
            periodOffset: periodOffset,
            inputScope: usageInputScope,
            availableDateBounds: availableDateBounds
        )
    }

    nonisolated private static func buildSnapshotOutput(
        events: [TokenUsageEvent],
        request: TokenUsageDashboardBuildRequest,
        periodFilterTotals: [TokenUsageDashboardPeriod: TokenUsageInputScopeTotals],
        calendarDayTotals: [String: TokenUsageInputScopeTotals],
        cachedContext: TokenUsageDashboardSnapshotBuildContext?,
        cachedContextKey: TokenUsageDashboardContextCacheKey?
    ) -> TokenUsageDashboardSnapshotBuildOutput {
        let resolvedPeriodFilterTotals = periodFilterTotals.isEmpty ? nil : periodFilterTotals
        let contextKey = TokenUsageDashboardContextCacheKey(events: events, request: request)
        let context: TokenUsageDashboardSnapshotBuildContext
        if contextKey == cachedContextKey, let cachedContext {
            context = cachedContext
        } else {
            context = TokenUsageDashboardSnapshotBuildContext(
                events: events,
                showAdvancedTools: request.showAdvancedTools,
                calendar: request.calendar
            )
        }

        let snapshotPair = TokenUsageDashboardSnapshot.buildPair(
            context: context,
            selectedTool: request.selectedTool,
            selectedPeriod: request.selectedPeriod,
            selectedCalendarDayID: request.selectedCalendarDayID,
            selectedProjectID: request.selectedProjectID,
            selectedSessionID: request.selectedSessionID,
            language: request.language,
            localAliases: request.localAliases,
            showAdvancedTools: request.showAdvancedTools,
            visibleTools: request.visibleAITools,
            now: request.now,
            proposedCalendarMonthStart: request.proposedCalendarMonthStart,
            calendar: request.calendar,
            periodFilterTotals: resolvedPeriodFilterTotals,
            availableDateBounds: request.availableDateBounds,
            calendarDayTotals: calendarDayTotals,
            periodOffset: request.periodOffset,
            inputScope: request.inputScope
        )
        return TokenUsageDashboardSnapshotBuildOutput(
            snapshotPair: snapshotPair,
            context: context,
            contextKey: contextKey
        )
    }

}

extension TokenUsageDashboardStore {
    private func loadEvents(for request: TokenUsageDashboardBuildRequest) -> TokenUsageDashboardEventLoadScope {
        Self.loadEvents(from: usageStore, for: request)
    }

    nonisolated private static func loadEvents(
        from usageStore: TokenUsageStore,
        for request: TokenUsageDashboardBuildRequest
    ) -> TokenUsageDashboardEventLoadScope {
        loadEvents(from: usageStore, for: request, cachedEvents: [], cachedDateRange: nil)
    }

    nonisolated private static func loadEvents(
        from usageStore: TokenUsageStore,
        for request: TokenUsageDashboardBuildRequest,
        cachedEvents: [TokenUsageEvent],
        cachedDateRange: TokenUsageDashboardSnapshot.DateRange?
    ) -> TokenUsageDashboardEventLoadScope {
        let requestedRange = eventLoadDateRange(for: request)
        let cacheCoverageRange = cacheCoverageDateRange(for: request, eventLoadRange: requestedRange)
        if let cachedDateRange,
           !cachedEvents.isEmpty,
           dateRange(cachedDateRange, contains: requestedRange) {
            return TokenUsageDashboardEventLoadScope(
                events: cachedEvents,
                cacheCoverageDateRange: cachedDateRange
            )
        }

        let events = usageStore.loadEvents(startingAt: requestedRange.start, endingBefore: requestedRange.end)
        return TokenUsageDashboardEventLoadScope(
            events: events,
            cacheCoverageDateRange: cacheCoverageRange
        )
    }

    private func loadEvents(
        for request: TokenUsageDashboardBuildRequest,
        includingCalendarMonth monthStart: Date
    ) -> [TokenUsageEvent] {
        Self.loadEvents(
            from: usageStore,
            ranges: [
                Self.eventLoadDateRange(for: request),
                Self.calendarMonthDateRange(startingAt: monthStart, calendar: request.calendar)
            ]
        )
    }

    nonisolated private static func loadEvents(
        from usageStore: TokenUsageStore,
        ranges: [TokenUsageDashboardSnapshot.DateRange]
    ) -> [TokenUsageEvent] {
        var eventsBySpanID = [String: TokenUsageEvent]()
        for range in ranges {
            let events = usageStore.loadEvents(startingAt: range.start, endingBefore: range.end)
            for event in events {
                eventsBySpanID[event.spanID] = event
            }
        }
        return eventsBySpanID.values.sorted {
            if $0.createdAt == $1.createdAt {
                return $0.spanID < $1.spanID
            }
            return $0.createdAt < $1.createdAt
        }
    }
}

extension TokenUsageDashboardStore {
    private func loadPanelSummary(for request: TokenUsageDashboardBuildRequest) -> TokenUsagePanelSummarySnapshot {
        Self.loadPanelSummaryIfAvailable(from: usageStore, for: request) ?? .empty
    }

    private func loadPeriodFilterTotals(
        for request: TokenUsageDashboardBuildRequest
    ) -> [TokenUsageDashboardPeriod: TokenUsageInputScopeTotals] {
        Self.loadPeriodFilterTotals(from: usageStore, for: request)
    }

    nonisolated private static func loadDateBounds(
        from usageStore: TokenUsageStore,
        for request: TokenUsageDashboardBuildRequest
    ) -> TokenUsageDashboardDateBounds {
        usageStore.dashboardDateBounds(
            dashboardToolsOnly: !request.showAdvancedTools,
            visibleTools: request.visibleAITools
        )
    }

    nonisolated private static func loadCalendarMonthSummary(
        from usageStore: TokenUsageStore,
        for request: TokenUsageDashboardBuildRequest
    ) -> TokenUsageDashboardCalendarMonthSummary {
        let monthStart = calendarMonthStart(for: request)
        let monthRange = calendarMonthDateRange(startingAt: monthStart, calendar: request.calendar)
        let endDate = monthRange.end
            ?? request.calendar.date(byAdding: .month, value: 1, to: monthStart)
            ?? monthStart
        let dayTokenTotals = usageStore.dashboardDayInputScopeTotals(
            startingAt: monthStart,
            endingBefore: endDate,
            calendar: request.calendar,
            dashboardToolsOnly: !request.showAdvancedTools,
            visibleTools: request.visibleAITools
        )
        return TokenUsageDashboardCalendarMonthSummary(
            monthStart: monthStart,
            dayTokenTotals: dayTokenTotals
        )
    }

    nonisolated private static func loadPeriodFilterTotals(
        from usageStore: TokenUsageStore,
        for request: TokenUsageDashboardBuildRequest
    ) -> [TokenUsageDashboardPeriod: TokenUsageInputScopeTotals] {
        usageStore.allPeriodInputScopeTotals(
            now: request.now,
            calendar: request.calendar,
            dashboardToolsOnly: !request.showAdvancedTools,
            visibleTools: request.visibleAITools
        )
    }

    nonisolated private static func loadPanelSummary(
        from usageStore: TokenUsageStore,
        for request: TokenUsageDashboardBuildRequest
    ) -> TokenUsagePanelSummarySnapshot {
        loadPanelSummaryIfAvailable(from: usageStore, for: request) ?? .empty
    }

    nonisolated private static func loadPanelSummaryIfAvailable(
        from usageStore: TokenUsageStore,
        for request: TokenUsageDashboardBuildRequest
    ) -> TokenUsagePanelSummarySnapshot? {
        let dayStart = request.calendar.startOfDay(for: request.now)
        let dayEnd = request.calendar.date(byAdding: .day, value: 1, to: dayStart) ?? request.now
        guard let summary = usageStore.dashboardSummaryIfAvailable(
            startingAt: dayStart,
            endingBefore: dayEnd,
            dashboardToolsOnly: !request.showAdvancedTools,
            visibleTools: request.visibleAITools
        ) else {
            return nil
        }
        return TokenUsagePanelSummarySnapshot(
            summary: summary,
            language: request.language
        )
    }

}

extension TokenUsageDashboardStore {
    nonisolated private static func eventLoadDateRange(
        for request: TokenUsageDashboardBuildRequest
    ) -> TokenUsageDashboardSnapshot.DateRange {
        if let selectedCalendarDayID = request.selectedCalendarDayID,
           let selectedDay = TokenUsageDashboardSnapshot.date(
            forDayID: selectedCalendarDayID,
            calendar: request.calendar
           ) {
            let start = request.calendar.startOfDay(for: selectedDay)
            let end = request.calendar.date(byAdding: .day, value: 1, to: start)
            return TokenUsageDashboardSnapshot.DateRange(start: start, end: end)
        }

        return TokenUsageDashboardSnapshot.cutoffDateRange(
            for: request.selectedPeriod,
            periodOffset: request.periodOffset,
            now: request.now,
            calendar: request.calendar
        )
    }

    nonisolated private static func calendarMonthDateRange(
        startingAt monthStart: Date,
        calendar: Calendar
    ) -> TokenUsageDashboardSnapshot.DateRange {
        TokenUsageDashboardSnapshot.DateRange(
            start: monthStart,
            end: calendar.date(byAdding: .month, value: 1, to: monthStart)
        )
    }

    nonisolated private static func cacheCoverageDateRange(
        for request: TokenUsageDashboardBuildRequest,
        eventLoadRange: TokenUsageDashboardSnapshot.DateRange
    ) -> TokenUsageDashboardSnapshot.DateRange {
        guard request.selectedCalendarDayID == nil, request.periodOffset == 0 else {
            return eventLoadRange
        }
        return TokenUsageDashboardSnapshot.DateRange(start: eventLoadRange.start, end: nil)
    }

    nonisolated private static func calendarMonthStart(
        for request: TokenUsageDashboardBuildRequest
    ) -> Date {
        let selectedDayMonth = request.selectedCalendarDayID
            .flatMap { TokenUsageDashboardSnapshot.date(forDayID: $0, calendar: request.calendar) }
            .map { TokenUsageDashboardSnapshot.monthStart(for: $0, calendar: request.calendar) }
        return TokenUsageDashboardSnapshot.normalizedCalendarMonthStart(
            availableDateBounds: request.availableDateBounds,
            now: request.now,
            proposedMonthStart: request.proposedCalendarMonthStart ?? selectedDayMonth,
            calendar: request.calendar
        )
    }

    nonisolated private static func dateRange(
        _ candidate: TokenUsageDashboardSnapshot.DateRange,
        contains target: TokenUsageDashboardSnapshot.DateRange
    ) -> Bool {
        if let candidateStart = candidate.start {
            guard let targetStart = target.start, targetStart >= candidateStart else {
                return false
            }
        }
        if let candidateEnd = candidate.end {
            guard let targetEnd = target.end, targetEnd <= candidateEnd else {
                return false
            }
        }
        return true
    }
}

extension TokenUsageDashboardStore {
    func setOnboardingPreviewEnabled(_ enabled: Bool) {
        guard isOnboardingPreviewEnabled != enabled else {
            return
        }

        isOnboardingPreviewEnabled = enabled
        snapshotCache.removeAll()
        selectedSessionID = nil
        liveUpdateMarker = .empty
        if enabled {
            rebuildSnapshot(trackLiveUpdates: false)
        } else {
            refreshAsync(trackLiveUpdates: false)
        }
    }

    func setSelectedTool(_ tool: TokenUsageAITool?) {
        let nextTool = tool.flatMap { candidate in
            candidate.isDashboardTool && (visibleAITools?.contains(candidate) ?? true) ? candidate : nil
        }
        guard selectedTool != nextTool else {
            return
        }

        selectedTool = nextTool
        selectedProjectID = nil
        selectedSessionID = nil
        showCachedSnapshot()
        refreshAsync(
            trackLiveUpdates: false,
            refreshesPanelSummary: false,
            reusesPeriodFilterTotals: true
        )
    }

    func setVisibleAITools(_ tools: Set<TokenUsageAITool>?) {
        let nextTools = tools.map { Set($0.filter(\.isDashboardTool)) }
        guard visibleAITools != nextTools else {
            return
        }

        visibleAITools = nextTools
        if let nextTools, let selectedTool, !nextTools.contains(selectedTool) {
            self.selectedTool = nil
            selectedProjectID = nil
            selectedSessionID = nil
        }
        if hasRebuiltSnapshot || isRefreshing {
            refreshAsync(
                trackLiveUpdates: false,
                reusesLoadedEvents: hasRebuiltSnapshot && !isRefreshing,
                reusesPeriodFilterTotals: false
            )
        } else {
            refreshPanelSummary()
        }
    }
}

extension TokenUsageDashboardStore {
    func setSelectedProjectID(_ projectID: String?) {
        selectedProjectID = projectID
        selectedSessionID = nil
        showCachedSnapshot()
        rebuildSnapshotFromCurrentEventsAsync()
    }

    func setSelectedPeriod(_ period: TokenUsageDashboardPeriod) {
        guard selectedPeriod != period || selectedCalendarDayID != nil || periodOffset != 0 else {
            return
        }
        selectedPeriod = period
        selectedCalendarDayID = nil
        selectedSessionID = nil
        periodOffset = 0
        showCachedSnapshot()
        refreshAsync(
            trackLiveUpdates: false,
            refreshesPanelSummary: false,
            reusesLoadedEvents: false,
            reusesPeriodFilterTotals: true
        )
    }

    func selectCalendarDay(_ dayID: String) {
        var calendar = Calendar.autoupdatingCurrent
        calendar.firstWeekday = 1
        guard TokenUsageDashboardSnapshot.date(forDayID: dayID, calendar: calendar) != nil else {
            return
        }

        selectedCalendarDayID = dayID
        selectedSessionID = nil
        periodOffset = 0
        if let date = TokenUsageDashboardSnapshot.date(forDayID: dayID, calendar: calendar) {
            calendarMonthStart = TokenUsageDashboardSnapshot.monthStart(for: date, calendar: calendar)
        }
        showCachedSnapshot()
        refreshAsync(
            trackLiveUpdates: false,
            refreshesPanelSummary: false,
            reusesLoadedEvents: false,
            reusesPeriodFilterTotals: true
        )
    }

    func selectTodayCalendarDay() {
        var calendar = Calendar.autoupdatingCurrent
        calendar.firstWeekday = 1
        let now = Date()
        selectedCalendarDayID = TokenUsageDashboardSnapshot.dayID(for: now, calendar: calendar)
        selectedSessionID = nil
        periodOffset = 0
        calendarMonthStart = TokenUsageDashboardSnapshot.monthStart(for: now, calendar: calendar)
        showCachedSnapshot()
        refreshAsync(
            trackLiveUpdates: false,
            refreshesPanelSummary: false,
            reusesLoadedEvents: false,
            reusesPeriodFilterTotals: true
        )
    }

    func clearSelectedCalendarDay() {
        selectedCalendarDayID = nil
        selectedSessionID = nil
        periodOffset = 0
        showCachedSnapshot()
        refreshAsync(
            trackLiveUpdates: false,
            refreshesPanelSummary: false,
            reusesLoadedEvents: false,
            reusesPeriodFilterTotals: true
        )
    }
}

extension TokenUsageDashboardStore {
    func selectSession(_ sessionID: String) {
        selectedSessionID = sessionID
        rebuildSnapshotFromCurrentEventsAsync()
    }

    func clearWorkItemSelection() {
        selectedSessionID = nil
        // A build still running may carry the focus or newer data, so it is replaced too.
        if showWorkItemBase(), !isRefreshing {
            return
        }
        workItemClearGeneration = rebuildSnapshotFromCurrentEventsAsync()
    }

    func updateAlias(for workItemID: String, alias: String) {
        var updated = SpillSettings.shared.tokenUsageLocalAliases
        let trimmed = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            updated.removeValue(forKey: workItemID)
        } else {
            updated[workItemID] = trimmed
        }
        SpillSettings.shared.tokenUsageLocalAliases = updated
        rebuildSnapshotFromCurrentEventsAsync()
    }
}

extension TokenUsageDashboardStore {
    func showPreviousCalendarMonth() {
        moveCalendarMonth(by: -1)
    }

    func showNextCalendarMonth() {
        moveCalendarMonth(by: 1)
    }

    func showPreviousPeriod() {
        periodOffset -= 1
        showCachedSnapshot()
        refreshAsync(
            trackLiveUpdates: false,
            refreshesPanelSummary: false,
            reusesLoadedEvents: false,
            reusesPeriodFilterTotals: true
        )
    }

    func showNextPeriod() {
        guard periodOffset < 0 else { return }
        periodOffset += 1
        showCachedSnapshot()
        refreshAsync(
            trackLiveUpdates: false,
            refreshesPanelSummary: false,
            reusesLoadedEvents: false,
            reusesPeriodFilterTotals: true
        )
    }

    func setLanguage(_ language: TokenMeteringLanguage) {
        guard self.language != language else {
            return
        }
        self.language = language
        if hasRebuiltSnapshot {
            refreshAsync(reusesLoadedEvents: true, reusesPeriodFilterTotals: true)
        } else {
            refreshPanelSummary()
        }
    }

    func setUsageInputScope(_ scope: TokenUsageInputScope) {
        guard usageInputScope != scope else {
            return
        }
        usageInputScope = scope
        if hasRebuiltSnapshot {
            rebuildSnapshotFromCurrentEventsAsync()
            return
        }
        if isRefreshing {
            refreshAsync(
                trackLiveUpdates: false,
                refreshesPanelSummary: false
            )
        }
    }
}

extension TokenUsageDashboardStore {
    var selectionScope: TokenUsageDashboardSelectionScope {
        TokenUsageDashboardSelectionScope(
            tool: selectedTool, period: selectedPeriod, periodOffset: periodOffset,
            calendarDayID: selectedCalendarDayID, projectID: selectedProjectID
        )
    }

    /// True while the published numbers still belong to the previous selection, so
    /// they must be hidden rather than shown under the new titles.
    var isAwaitingSelection: Bool {
        appliedSelectionScope.map { $0 != selectionScope } ?? false
    }

    /// The read for the new selection ended without a result.
    var didFailToLoadSelection: Bool {
        isAwaitingSelection && !isRefreshing
    }

    /// The folder choices on screen still describe this selection.
    var keepsFolderFilters: Bool {
        appliedSelectionScope?.differsOnlyInProject(from: selectionScope) ?? false
    }

    var selectedCalendarDayTitle: String? {
        var calendar = Calendar.autoupdatingCurrent
        calendar.firstWeekday = 1
        return selectedCalendarDayID.flatMap {
            TokenUsageDashboardSnapshot.formatCalendarDayID(
                $0, calendar: calendar, locale: .autoupdatingCurrent, timeZone: .autoupdatingCurrent
            )
        }
    }

    private func recordAppliedScope(
        request: TokenUsageDashboardBuildRequest,
        pair: TokenUsageDashboardSnapshotPair
    ) {
        let scope = TokenUsageDashboardSelectionScope(
            tool: request.selectedTool, period: request.selectedPeriod, periodOffset: request.periodOffset,
            calendarDayID: request.selectedCalendarDayID, projectID: pair.filtered.selectedProjectID
        )
        if appliedSelectionScope != scope {
            appliedSelectionScope = scope
        }
        // Work Item views are not cached: they are narrowed from the view without the focus.
        guard !isOnboardingPreviewEnabled, request.selectedSessionID == nil else { return }
        snapshotCache.store(.init(
            key: .init(scope: scope, request: request, calendarMonthStart: pair.calendarMonthStart),
            pair: pair,
            unfilteredScope: appliedUnfilteredScope
        ))
    }

    private func showCachedSnapshot() {
        guard hasRebuiltSnapshot, !isOnboardingPreviewEnabled, selectedSessionID == nil else { return }
        let request = snapshotBuildRequest()
        let key = TokenUsageDashboardSnapshotCache.Key(
            scope: selectionScope, request: request, calendarMonthStart: calendarMonthStart
        )
        guard let entry = snapshotCache.entry(for: key) else { return }
        events = []
        loadedEventsDateRange = nil
        appliedSnapshotDataRevision = nil
        appliedUnfilteredScope = entry.unfilteredScope
        snapshotInputScope = request.inputScope
        snapshot = entry.pair.filtered
        unfilteredSnapshot = entry.pair.unfiltered
        appliedSelectionScope = key.scope
    }

    /// The unfocused view of this same selection, possibly older than the newest records.
    private func matchingWorkItemBase(
        for request: TokenUsageDashboardBuildRequest
    ) -> TokenUsageDashboardWorkItemBase? {
        guard let workItemBase, let workItemBaseKey,
              workItemBaseKey == TokenUsageDashboardSnapshotCache.Key(
                  scope: selectionScope, request: request, calendarMonthStart: calendarMonthStart
              )
        else { return nil }
        return workItemBase
    }

    /// Only a base read at the newest data may be narrowed to another Work Item.
    private func currentWorkItemBase(for request: TokenUsageDashboardBuildRequest) -> TokenUsageDashboardSnapshotPair? {
        guard let base = matchingWorkItemBase(for: request),
              base.dataRevision == usageStore.dashboardDataRevision
        else { return nil }
        return base.pair
    }

    /// Shows the same selection without its focus. Returns true only when nothing newer
    /// has arrived; otherwise the caller still has to refresh what is now on screen.
    private func showWorkItemBase() -> Bool {
        guard !isOnboardingPreviewEnabled,
              let base = matchingWorkItemBase(for: snapshotBuildRequest())
        else {
            return false
        }
        events = []
        loadedEventsDateRange = nil
        appliedSnapshotDataRevision = base.dataRevision
        snapshot = base.pair.filtered
        unfilteredSnapshot = base.pair.unfiltered
        return base.dataRevision == usageStore.dashboardDataRevision
    }

    func clearPreview(for scope: TokenUsageClearScope) -> TokenUsageClearPreview {
        let matchingEvents = events(matching: scope)
        let totalTokens = matchingEvents.reduce(0) { $0 + $1.totalTokens }
        return TokenUsageClearPreview(
            scopeTitle: scopeTitle(for: scope),
            eventCount: matchingEvents.count,
            totalTokens: totalTokens,
            scope: scope,
            spanIDs: scope == .all ? [] : Set(matchingEvents.map(\.spanID))
        )
    }

    func clearEvents(in scope: TokenUsageClearScope) {
        clearEvents(clearPreview(for: scope))
    }

    func clearEvents(_ preview: TokenUsageClearPreview) {
        let scope = preview.scope
        guard SpillBuildOptions.developerOptionsEnabled else {
            return
        }
        do {
            if scope == .all {
                try usageStore.clearEvents()
            } else {
                try usageStore.deleteEvents(spanIDs: preview.spanIDs)
            }
            liveUpdateMarker = .empty
            isOnboardingPreviewEnabled = false
            snapshotCache.removeAll()
            workItemBase = nil
            if selectedSessionID != nil,
               snapshot.selectedSession == nil || scope.id.contains(selectedSessionID ?? "") {
                selectedSessionID = nil
            }
            refresh(trackLiveUpdates: false)
        } catch {
            lastError = TokenMeteringL10n.text(.clearFailed, language: language)
        }
    }
}

extension TokenUsageDashboardStore {
    private func events(matching scope: TokenUsageClearScope) -> [TokenUsageEvent] {
        let now = Date()
        var calendar = Calendar.autoupdatingCurrent
        calendar.firstWeekday = 1
        // Deliberately a fresh, complete load rather than the cached `events` property, which
        // can be empty even with real data present -- the SQL refresh path never populates it.
        let allEvents = usageStore.loadEvents()
        // Narrow to the tools the screen counts: hidden tools are never deleted from here.
        let request = snapshotBuildRequest()
        let dashboardEvents = allEvents.filter { event in
            (request.showAdvancedTools || event.aiTool.isDashboardTool)
                && (request.visibleAITools?.contains(event.aiTool) ?? true)
        }

        switch scope {
        case .all:
            return allEvents
        case .currentScope:
            let periodEvents = TokenUsageDashboardSnapshot.filterEvents(
                dashboardEvents,
                selectedPeriod: selectedPeriod,
                selectedCalendarDayID: selectedCalendarDayID,
                now: now,
                calendar: calendar,
                periodOffset: periodOffset
            )
            let visibleEvents = selectedTool.map { tool in
                periodEvents.filter { $0.aiTool == tool }
            } ?? periodEvents
            let projectEvents = selectedProjectID.map { projectID in
                visibleEvents.filter { $0.projectID == projectID }
            } ?? visibleEvents
            guard let selectedSessionID else {
                return projectEvents
            }
            return projectEvents.filter {
                TokenUsageDashboardSnapshot.workItemID(for: $0, calendar: calendar) == selectedSessionID
            }
        case let .tool(tool):
            return dashboardEvents.filter { $0.aiTool == tool }
        case let .period(period):
            return TokenUsageDashboardSnapshot.filterEvents(
                dashboardEvents,
                selectedPeriod: period,
                now: now,
                calendar: calendar
            )
        case let .workItem(id):
            return dashboardEvents.filter {
                (selectedTool == nil || $0.aiTool == selectedTool)
                    && TokenUsageDashboardSnapshot.workItemID(for: $0, calendar: calendar) == id
            }
        }
    }

    private func scopeTitle(for scope: TokenUsageClearScope) -> String {
        switch scope {
        case .all:
            return TokenMeteringL10n.text(.allLocalData, language: language)
        case .currentScope:
            if let selectedSessionID,
               let selectedSession = snapshot.sessions.first(where: { $0.id == selectedSessionID }) {
                return selectedSession.title
            }
            if let selectedCalendarDayTitle = snapshot.selectedCalendarDayTitle {
                return selectedCalendarDayTitle
            }
            return TokenMeteringL10n.text(.currentDashboardScope, language: language)
        case let .tool(tool):
            return tool.dashboardLabel(language: language)
        case let .period(period):
            return period.title(language: language)
        case let .workItem(id):
            return snapshot.sessions.first { $0.id == id }?.title
                ?? TokenMeteringL10n.text(.selectedWorkItem, language: language)
        }
    }
}

extension TokenUsageDashboardStore {
    private func moveCalendarMonth(by value: Int) {
        var calendar = Calendar.autoupdatingCurrent
        calendar.firstWeekday = 1
        let now = Date()
        let currentMonth = calendarMonthStart
            ?? TokenUsageDashboardSnapshot.monthStart(for: now, calendar: calendar)
        let proposedMonth = calendar.date(byAdding: .month, value: value, to: currentMonth)
            ?? currentMonth
        calendarMonthStart = proposedMonth
        let dataRevision = usageStore.dashboardDataRevision
        // A pending filter/data refresh owns the analytics scope. Rebuild that latest
        // request rather than projecting the previously published scope over it.
        guard hasRebuiltSnapshot, !isOnboardingPreviewEnabled,
              !isRefreshing || isRefreshingCalendarOnly,
              scheduledRefreshTask == nil, !hasDeferredSnapshotRefresh,
              appliedSnapshotDataRevision == dataRevision else {
            refreshAsync(trackLiveUpdates: false, refreshesPanelSummary: false)
            return
        }
        let request = snapshotBuildRequest()
        let generation = snapshotBuildGate.next()
        let snapshotBuildGate = snapshotBuildGate
        let previousSnapshot = snapshot
        let previousUnfilteredSnapshot = unfilteredSnapshot
        let currentBase = workItemBase
        let usageStore = usageStore
        let currentEvents = events
        let currentLoadedEventsDateRange = loadedEventsDateRange
        isRefreshingCalendarOnly = true
        isRefreshing = true

        snapshotBuildQueue.async { [weak self] in
            // Superseded rapid clicks do no SQL work, and cannot publish later.
            guard snapshotBuildGate.isCurrent(generation) else { return }
            let month = Self.calendarMonthStart(for: request)
            let totals = usageStore.withDatabaseConnection(nil, default: nil) { database -> [String: TokenUsageInputScopeTotals]? in
                let failures = TokenUsageQueryFailureObserver()
                let totals = usageStore.dashboardDayInputScopeTotals(
                    startingAt: month,
                    endingBefore: request.calendar.date(byAdding: .month, value: 1, to: month) ?? month,
                    calendar: request.calendar,
                    dashboardToolsOnly: !request.showAdvancedTools,
                    visibleTools: request.visibleAITools,
                    database: database,
                    failureObserver: failures
                )
                return failures.didFail ? nil : totals
            }
            guard let totals else {
                DispatchQueue.main.async { [weak self] in
                    self?.restoreStateAfterFailedSQLBuild(generation: generation, resetLoadState: false)
                }
                return
            }
            let pair = TokenUsageDashboardSnapshotPair(
                filtered: previousSnapshot.replacingCalendarMonth(month, dayTotals: totals, request: request),
                unfiltered: previousUnfilteredSnapshot.replacingCalendarMonth(month, dayTotals: totals, request: request),
                calendarMonthStart: month
            )
            let nextBase = currentBase.flatMap { base -> TokenUsageDashboardWorkItemBase? in
                guard base.dataRevision == dataRevision else { return nil }
                return TokenUsageDashboardWorkItemBase(
                    pair: TokenUsageDashboardSnapshotPair(
                        filtered: base.pair.filtered.replacingCalendarMonth(month, dayTotals: totals, request: request),
                        unfiltered: base.pair.unfiltered.replacingCalendarMonth(month, dayTotals: totals, request: request),
                        calendarMonthStart: month
                    ),
                    dataRevision: dataRevision
                )
            }

            DispatchQueue.main.async { [weak self] in
                guard let self, self.snapshotBuildGate.isCurrent(generation) else {
                    return
                }
                guard usageStore.dashboardDataRevision == dataRevision else {
                    self.refreshAsync(trackLiveUpdates: false, refreshesPanelSummary: false)
                    return
                }
                self.applySnapshotPair(
                    pair,
                    request: request,
                    loadedEvents: currentEvents,
                    inputScope: request.inputScope,
                    trackLiveUpdates: false,
                    previousEvents: nil,
                    previousSnapshot: previousSnapshot,
                    previousUnfilteredSnapshot: previousUnfilteredSnapshot,
                    loadedEventsDateRange: currentLoadedEventsDateRange,
                    periodFilterTotals: nil,
                    panelSummary: nil,
                    workItemBase: nextBase
                )
            }
        }
    }
}

extension TokenUsageDashboardStore {
    func isLiveUpdated(_ id: String) -> Bool {
        liveUpdateMarker.contains(id)
    }

    private func publishLiveUpdates(
        previousEvents: [TokenUsageEvent],
        nextEvents: [TokenUsageEvent],
        previousSnapshot: TokenUsageDashboardSnapshot,
        nextSnapshot: TokenUsageDashboardSnapshot,
        previousUnfilteredSnapshot: TokenUsageDashboardSnapshot,
        nextUnfilteredSnapshot: TokenUsageDashboardSnapshot
    ) {
        let ids = Self.liveUpdateIDs(
            previousEvents: previousEvents,
            nextEvents: nextEvents,
            previousSnapshot: previousSnapshot,
            nextSnapshot: nextSnapshot,
            previousUnfilteredSnapshot: previousUnfilteredSnapshot,
            nextUnfilteredSnapshot: nextUnfilteredSnapshot,
            selectedTool: selectedTool,
            selectedPeriod: selectedPeriod,
            selectedCalendarDayID: selectedCalendarDayID,
            selectedProjectID: selectedProjectID
        )
        guard !ids.isEmpty else {
            return
        }

        clearLiveUpdateTask?.cancel()
        let nextSequence = liveUpdateMarker.sequence + 1
        liveUpdateMarker = TokenUsageLiveUpdateMarker(ids: ids, sequence: nextSequence)
        clearLiveUpdateTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            await MainActor.run { [weak self] in
                guard let self, self.liveUpdateMarker.sequence == nextSequence else {
                    return
                }
                self.liveUpdateMarker = .empty
            }
        }
    }
}

extension TokenUsageDashboardStore {
    private static func liveUpdateIDs(
        previousEvents: [TokenUsageEvent],
        nextEvents: [TokenUsageEvent],
        previousSnapshot: TokenUsageDashboardSnapshot,
        nextSnapshot: TokenUsageDashboardSnapshot,
        previousUnfilteredSnapshot: TokenUsageDashboardSnapshot,
        nextUnfilteredSnapshot: TokenUsageDashboardSnapshot,
        selectedTool: TokenUsageAITool?,
        selectedPeriod: TokenUsageDashboardPeriod,
        selectedCalendarDayID: String?,
        selectedProjectID: String?
    ) -> Set<String> {
        let previousPeriodEvents = dashboardEvents(
            previousEvents,
            selectedTool: nil,
            selectedPeriod: selectedPeriod,
            selectedCalendarDayID: selectedCalendarDayID
        )
        let nextPeriodEvents = dashboardEvents(
            nextEvents,
            selectedTool: nil,
            selectedPeriod: selectedPeriod,
            selectedCalendarDayID: selectedCalendarDayID
        )
        let previousVisibleEvents = selectedTool.map { tool in
            previousPeriodEvents.filter { $0.aiTool == tool }
        } ?? previousPeriodEvents
        let nextVisibleEvents = selectedTool.map { tool in
            nextPeriodEvents.filter { $0.aiTool == tool }
        } ?? nextPeriodEvents
        let previousProjectEvents = selectedProjectID.map { projectID in
            previousVisibleEvents.filter { $0.projectID == projectID }
        } ?? previousVisibleEvents
        let nextProjectEvents = selectedProjectID.map { projectID in
            nextVisibleEvents.filter { $0.projectID == projectID }
        } ?? nextVisibleEvents

        var ids = Set<String>()

        appendChangedTotals(
            to: &ids,
            previous: tokenTotals(previousPeriodEvents, by: { $0.aiTool.rawValue }),
            next: tokenTotals(nextPeriodEvents, by: { $0.aiTool.rawValue }),
            prefixes: ["tool", "filter:tool"]
        )
        if previousPeriodEvents.reduce(0, { $0 + $1.totalTokens }) != nextPeriodEvents.reduce(0, { $0 + $1.totalTokens }) {
            ids.insert("filter:tool:all")
        }

        appendChangedTotals(
            to: &ids,
            previous: tokenTotals(previousProjectEvents, by: { $0.taskType.rawValue }),
            next: tokenTotals(nextProjectEvents, by: { $0.taskType.rawValue }),
            prefixes: ["task"]
        )
        appendChangedTotals(
            to: &ids,
            previous: tokenTotals(previousProjectEvents, by: { $0.stage.rawValue }),
            next: tokenTotals(nextProjectEvents, by: { $0.stage.rawValue }),
            prefixes: ["stage"]
        )
        appendChangedTotals(
            to: &ids,
            previous: tokenTotals(previousProjectEvents, by: { modelKey($0.model) }),
            next: tokenTotals(nextProjectEvents, by: { modelKey($0.model) }),
            prefixes: ["model"]
        )
        appendChangedTotals(
            to: &ids,
            previous: sourceTotals(previousProjectEvents),
            next: sourceTotals(nextProjectEvents),
            prefixes: ["source"]
        )

        appendChangedRows(to: &ids, previous: previousSnapshot.kpis, next: nextSnapshot.kpis, prefix: "kpi")
        appendChangedRows(to: &ids, previous: previousSnapshot.toolRows, next: nextSnapshot.toolRows, prefix: "tool")
        appendChangedRows(to: &ids, previous: previousSnapshot.modelRows, next: nextSnapshot.modelRows, prefix: "model")
        appendChangedRows(to: &ids, previous: previousSnapshot.workflowUsage.rows, next: nextSnapshot.workflowUsage.rows, prefix: "workflow_usage")
        appendChangedRows(to: &ids, previous: previousSnapshot.inputAccounting.rows, next: nextSnapshot.inputAccounting.rows, prefix: "input_accounting")
        appendChangedRows(to: &ids, previous: previousSnapshot.taskRows, next: nextSnapshot.taskRows, prefix: "task")
        appendChangedRows(to: &ids, previous: previousSnapshot.stageRows, next: nextSnapshot.stageRows, prefix: "stage")
        appendChangedRows(to: &ids, previous: previousSnapshot.sourceRows, next: nextSnapshot.sourceRows, prefix: "source")
        appendChangedRows(to: &ids, previous: previousSnapshot.sessions, next: nextSnapshot.sessions, prefix: "session")
        appendChangedRows(to: &ids, previous: previousUnfilteredSnapshot.toolRows, next: nextUnfilteredSnapshot.toolRows, prefix: "tool")

        return ids
    }
}

extension TokenUsageDashboardStore {
    private static func appendChangedRows(
        to ids: inout Set<String>,
        previous: [TokenUsageDashboardKPI],
        next: [TokenUsageDashboardKPI],
        prefix: String
    ) {
        let previousByID = Dictionary(uniqueKeysWithValues: previous.map { ($0.id, $0) })
        for row in next where previousByID[row.id] != row {
            ids.insert("\(prefix):\(row.id)")
        }
    }

    private static func appendChangedRows(
        to ids: inout Set<String>,
        previous: [TokenUsageDashboardBarRow],
        next: [TokenUsageDashboardBarRow],
        prefix: String
    ) {
        let previousByID = Dictionary(uniqueKeysWithValues: previous.map { ($0.id, $0) })
        for row in next where previousByID[row.id] != row {
            ids.insert("\(prefix):\(row.id)")
        }
    }

    private static func appendChangedRows(
        to ids: inout Set<String>,
        previous: [TokenUsageDashboardSessionRow],
        next: [TokenUsageDashboardSessionRow],
        prefix: String
    ) {
        let previousByID = Dictionary(uniqueKeysWithValues: previous.map { ($0.id, $0) })
        for row in next where previousByID[row.id] != row {
            ids.insert("\(prefix):\(row.id)")
        }
    }

    private static func appendChangedTotals(
        to ids: inout Set<String>,
        previous: [String: Int],
        next: [String: Int],
        prefixes: [String]
    ) {
        for key in Set(previous.keys).union(next.keys) {
            let previousValue = previous[key, default: 0]
            let nextValue = next[key, default: 0]
            guard nextValue > 0, previousValue != nextValue else {
                continue
            }
            for prefix in prefixes {
                ids.insert("\(prefix):\(key)")
            }
        }
    }
}

extension TokenUsageDashboardStore {
    private static func dashboardEvents(
        _ events: [TokenUsageEvent],
        selectedTool: TokenUsageAITool?,
        selectedPeriod: TokenUsageDashboardPeriod,
        selectedCalendarDayID: String?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [TokenUsageEvent] {
        let filteredEvents = events.filter { event in
            guard event.aiTool.isDashboardTool else {
                return false
            }
            return selectedTool.map { event.aiTool == $0 } ?? true
        }
        return TokenUsageDashboardSnapshot.filterEvents(
            filteredEvents,
            selectedPeriod: selectedPeriod,
            selectedCalendarDayID: selectedCalendarDayID,
            now: now,
            calendar: calendar
        )
    }

    private static func tokenTotals(
        _ events: [TokenUsageEvent],
        by key: (TokenUsageEvent) -> String
    ) -> [String: Int] {
        Dictionary(grouping: events, by: key)
            .mapValues { groupedEvents in
                groupedEvents.reduce(0) { $0 + $1.totalTokens }
            }
    }

    private static func sourceTotals(_ events: [TokenUsageEvent]) -> [String: Int] {
        var totals: [String: Int] = [:]
        for event in events {
            totals["system", default: 0] += event.tokenBreakdown.system
            totals["user", default: 0] += event.tokenBreakdown.user
            totals["history", default: 0] += event.tokenBreakdown.history
            totals["repo_context", default: 0] += event.tokenBreakdown.repoContext
            totals["tool_output", default: 0] += event.tokenBreakdown.toolOutput
            totals["generated_output", default: 0] += event.tokenBreakdown.generatedOutput
            totals["unknown", default: 0] += event.tokenBreakdown.unknown
        }
        return totals
    }

    private static func modelKey(_ model: String) -> String {
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = trimmed.lowercased()
        if trimmed.isEmpty || lowered == "unknown" || lowered == "unknown_model" || lowered == "model_unknown" || lowered == "unavailable" {
            return "model_unavailable"
        }
        return trimmed
    }
}
