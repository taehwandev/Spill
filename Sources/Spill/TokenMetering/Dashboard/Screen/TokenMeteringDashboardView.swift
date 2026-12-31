import AppKit
import SwiftUI

private struct TokenUsageClearRequest: Identifiable {
    let id = UUID()
    let scope: TokenUsageClearScope
    let preview: TokenUsageClearPreview
}

/// The AI dashboard: a sidebar that holds the period total, the AI tools with
/// their limits, and the local utilities; a main workspace with the headline
/// usage, trend, breakdown, and Work Items; and a detail column that appears
/// while a Work Item is selected.
struct TokenMeteringDashboardView: View {
    @ObservedObject var store: TokenUsageDashboardStore
    @ObservedObject var cloudServiceStatusStore: CloudServiceStatusStore
    @ObservedObject var aiStatusStore: AIStatusStore
    @ObservedObject private var settings: SpillSettings
    @State private var isCalendarPickerPresented = false
    @State private var isServiceStatusPresented = false
    @State private var pendingClearRequest: TokenUsageClearRequest?
    @State private var aliasText = ""
    @State private var resolvedLanguage: TokenMeteringLanguage
    @State private var aiToolVisibilityObserver: NSObjectProtocol?
    @State private var visibleAIToolsSyncTask: Task<Void, Never>?
    // Held here so the choices survive the layout change a selection causes.
    @State private var showsAllSessions = false
    // Window-driven layout inputs; each changes only when the window or the
    // content above Work Items does.
    @State private var viewportSize = CGSize.zero
    @State private var sessionListTop: CGFloat?
    @StateObject private var limitStore: TokenUsageDashboardLimitStore
    private var limitSnapshots: [TokenUsageLimitSnapshot] { limitStore.snapshots }
    private let setupActionStore: TokenMeteringSetupActionStore
    private let refreshAction: () -> Void
    private let settingsAction: () -> Void
    private let developerOptionsAction: () -> Void
    private let syncsVisibleAITools: Bool
    private let titleDidChange: () -> Void

    static let sidebarWidth: CGFloat = 232
    static let inspectorWidth: CGFloat = 304
    static let scrollContentSpace = "tokenDashboardScrollContent"
    /// Content width from which the breakdown shows three lists side by side
    /// and Work Items two columns.
    static let wideContentWidth: CGFloat = 660
    private static let contentPadding: CGFloat = 14

    var body: some View {
        VStack(spacing: 0) {
            topHeader

            Divider()
                .background(Color.primary.opacity(0.05))

            dashboardBody
        }
        .background(VisualEffectView(material: .sidebar, blendingMode: .withinWindow))
        .frame(
            minWidth: TokenMeteringDashboardWindowMetrics.minimumContentSize.width,
            minHeight: TokenMeteringDashboardWindowMetrics.minimumContentSize.height
        )
        // Limit snapshots refresh whenever the panel summary does — the same
        // cadence that already tracks collection cycles — so the sidebar needs
        // no timer of its own. File reads run off the main thread and coalesce.
        .onReceive(
            NotificationCenter.default.publisher(
                for: TokenUsageLimitInboxMonitor.limitsDidChangeNotification
            )
        ) { _ in
            // Limits change on their own cadence, so they cannot wait for the
            // panel summary to publish for some unrelated reason.
            limitStore.refresh()
        }
        .onReceive(store.$panelSummary) { _ in
            limitStore.refresh()
        }
        .onAppear {
            limitStore.refresh()
            let language = TokenMeteringLanguage.current(appLanguage: settings.appLanguage)
            resolvedLanguage = language
            titleDidChange()
            store.setLanguage(language)
            store.setUsageInputScope(settings.tokenUsageInputScope)
            syncOnboardingPreviewFromSettings()
            syncAliasText(for: store.selectedSessionID)
            if syncsVisibleAITools {
                installAIToolVisibilityObserver()
                syncVisibleAITools()
            }
        }
        .onDisappear {
            visibleAIToolsSyncTask?.cancel()
            visibleAIToolsSyncTask = nil
            removeAIToolVisibilityObserver()
        }
        .onChange(of: settings.appLanguage) { _, appLanguage in
            let language = TokenMeteringLanguage.current(appLanguage: appLanguage)
            resolvedLanguage = language
            titleDidChange()
            store.setLanguage(language)
        }
        .onChange(of: settings.tokenUsageDashboardOnboardingPreviewEnabled) { _, _ in
            syncOnboardingPreviewFromSettings()
        }
        .onChange(of: settings.tokenUsageInputScope) { _, scope in
            store.setUsageInputScope(scope)
        }
        .onChange(of: settings.hiddenTokenUsageAITools) { _, _ in
            scheduleVisibleAIToolsSync()
        }
        .onChange(of: settings.hiddenLocalAIToolKinds) { _, _ in
            scheduleVisibleAIToolsSync()
        }
        .onChange(of: store.selectedSessionID) { _, newID in
            syncAliasText(for: newID)
        }
        .onChange(of: store.selectedTool) { _, _ in showsAllSessions = false }
        .onChange(of: store.selectedPeriod) { _, _ in showsAllSessions = false }
        .onChange(of: store.selectedProjectID) { _, _ in showsAllSessions = false }
        .alert(
            t(.deleteTokenDataTitle),
            isPresented: Binding(
                get: { pendingClearRequest != nil },
                set: { isPresented in
                    if !isPresented {
                        pendingClearRequest = nil
                    }
                }
            ),
            presenting: pendingClearRequest
        ) { request in
            Button(t(.deleteTokenDataCancel), role: .cancel) {
                pendingClearRequest = nil
            }
            Button(t(.deleteTokenDataConfirm), role: .destructive) {
                store.clearEvents(in: request.scope)
                pendingClearRequest = nil
            }
        } message: { request in
            Text(TokenMeteringL10n.deleteTokenDataMessage(
                scope: request.preview.scopeTitle,
                eventCount: request.preview.eventCount,
                tokens: TokenUsageDashboardSnapshot.formatTokens(request.preview.totalTokens),
                language: currentLanguage
            ))
        }
    }

}

extension TokenMeteringDashboardView {
    init(
        store: TokenUsageDashboardStore,
        cloudServiceStatusStore: CloudServiceStatusStore = CloudServiceStatusStore(),
        aiStatusStore: AIStatusStore = AIStatusStore(),
        settings: SpillSettings = .shared,
        limitStore: TokenUsageDashboardLimitStore = TokenUsageDashboardLimitStore(),
        setupActionStore: TokenMeteringSetupActionStore = .shared,
        refreshAction: @escaping () -> Void = {},
        settingsAction: @escaping () -> Void = {},
        developerOptionsAction: @escaping () -> Void = {},
        syncsVisibleAITools: Bool = true,
        titleDidChange: @escaping () -> Void = {}
    ) {
        self.store = store
        self.cloudServiceStatusStore = cloudServiceStatusStore
        self.aiStatusStore = aiStatusStore
        _settings = ObservedObject(wrappedValue: settings)
        _limitStore = StateObject(wrappedValue: limitStore)
        _resolvedLanguage = State(initialValue: TokenMeteringLanguage.current(appLanguage: settings.appLanguage))
        self.setupActionStore = setupActionStore
        self.refreshAction = refreshAction
        self.settingsAction = settingsAction
        self.developerOptionsAction = developerOptionsAction
        self.syncsVisibleAITools = syncsVisibleAITools
        self.titleDidChange = titleDidChange
    }

    private func t(_ key: TokenMeteringTextKey) -> String {
        TokenMeteringL10n.text(
            key,
            language: currentLanguage
        )
    }

    private var currentLanguage: TokenMeteringLanguage {
        resolvedLanguage
    }

    private var selectedControlAccent: Color {
        store.selectedTool?.dashboardTint ?? SpillSurfaceStyle.brandTint
    }

    private var dashboardBody: some View {
        HStack(alignment: .top, spacing: 0) {
            sidebar
                .frame(width: Self.sidebarWidth)
                .modifier(EmptyDashboardDimming(isActive: showsEmptyDashboardOverlay))

            Divider()
                .background(Color.primary.opacity(0.05))

            mainWorkspace

            if let selectedSession = store.snapshot.selectedSession,
               !showsDashboardPlaceholder {
                Divider()
                    .background(Color.primary.opacity(0.05))
                receiverPanel(selectedSession)
                    .padding(.horizontal, 14)
                    .frame(width: Self.inspectorWidth)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.18), value: store.selectedSessionID)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var sidebar: some View {
        TokenMeteringDashboardSidebar(
            store: store,
            cloudServiceStatusStore: cloudServiceStatusStore,
            aiStatusStore: aiStatusStore,
            settings: settings,
            setupActionStore: setupActionStore,
            language: currentLanguage,
            limitsPresentation: limitsPresentation
        )
    }

    private var mainWorkspace: some View {
        VStack(spacing: 0) {
            periodBar

            Divider()
                .background(Color.primary.opacity(0.05))

            ZStack(alignment: .top) {
                analysisScroll
                    .modifier(EmptyDashboardDimming(isActive: showsEmptyDashboardOverlay))

                if showsEmptyDashboardOverlay {
                    emptyDashboardGuide
                        .frame(maxWidth: 680)
                        .padding(.top, 42)
                        .padding(.horizontal, 32)
                        .shadow(color: Color.black.opacity(0.18), radius: 20, x: 0, y: 12)
                        .transition(.opacity.combined(with: .scale(scale: 0.98)))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var periodBar: some View {
        TokenMeteringDashboardPeriodBar(
            store: store,
            isCalendarPickerPresented: $isCalendarPickerPresented,
            language: currentLanguage,
            selectedControlAccent: selectedControlAccent
        )
        .padding(.horizontal, Self.contentPadding)
        .padding(.vertical, 7)
    }
}

extension TokenMeteringDashboardView {
    private var analysisScroll: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 10) {
                if showsDashboardPlaceholder || hasAnyDashboardEvents {
                    heroSection
                    TokenMeteringDashboardTrendSection(
                        store: store,
                        language: currentLanguage,
                        accent: selectedControlAccent,
                        showsPlaceholder: showsDashboardPlaceholder
                    )
                    lowerSection
                } else {
                    emptyDashboardGuide
                }
            }
            .padding(.horizontal, Self.contentPadding)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .coordinateSpace(.named(Self.scrollContentSpace))
        }
        .onGeometryChange(for: CGSize.self, of: \.size) { size in
            viewportSize = size
        }
    }

    private var isWideContent: Bool {
        viewportSize.width - Self.contentPadding * 2 >= Self.wideContentWidth
    }

    private var heroSection: some View {
        TokenMeteringDashboardHeroSection(
            store: store,
            language: currentLanguage,
            accent: selectedControlAccent,
            showsPlaceholder: showsDashboardPlaceholder
        )
    }

    /// Breakdown above Work Items, which fill the rest of the window; while a
    /// Work Item is selected the detail column narrows the workspace and Work
    /// Items come first.
    @ViewBuilder
    private var lowerSection: some View {
        if store.snapshot.selectedSession == nil || showsDashboardPlaceholder {
            insightsCard
            sessionsCard
        } else {
            sessionsCard
            insightsCard
        }
    }

    private var insightsCard: some View {
        TokenMeteringDashboardInsightsCard(
            store: store,
            language: currentLanguage,
            showsPlaceholder: showsDashboardPlaceholder,
            isWide: isWideContent
        )
    }

    private var sessionsCard: some View {
        TokenMeteringDashboardSessionsCard(
            store: store,
            language: currentLanguage,
            accent: selectedControlAccent,
            showsPlaceholder: showsDashboardPlaceholder,
            columnCount: isWideContent ? 2 : 1,
            collapsedLimit: collapsedSessionLimit,
            listTop: $sessionListTop,
            showsAllSessions: $showsAllSessions,
            requestClear: requestClear
        )
    }

    private var collapsedSessionLimit: Int {
        // Stacked first, Work Items must not push the breakdown away, but the
        // selected row has to stay listed however far down it was picked.
        if let selectedID = store.selectedSessionID,
           let index = store.snapshot.sessions.firstIndex(where: { $0.id == selectedID }) {
            return max(TokenMeteringDashboardSessionsCard.minimumSessionLimit, index + 1)
        }
        return TokenMeteringDashboardSessionsCard.collapsedLimit(
            viewportHeight: viewportSize.height,
            listTop: sessionListTop,
            columns: isWideContent ? 2 : 1
        )
    }

    private func receiverPanel(_ selectedSession: TokenUsageDashboardSessionRow) -> some View {
        TokenMeteringDashboardDetailPanel(
            session: selectedSession,
            snapshot: store.snapshot,
            inputScope: store.snapshotInputScope,
            aliasText: $aliasText,
            language: currentLanguage,
            liveUpdateMarker: store.liveUpdateMarker,
            isLiveUpdated: { store.isLiveUpdated($0) },
            clearSelection: {
                store.clearWorkItemSelection()
            },
            updateAlias: { workItemID, alias in
                store.updateAlias(for: workItemID, alias: alias)
            }
        )
    }

    private var topHeader: some View {
        TokenMeteringDashboardHeader(
            language: currentLanguage,
            appLanguage: settings.appLanguage,
            lastUpdated: store.snapshot.overallLastUpdatedString,
            isPrivateUsageUploadActive: isPrivateUsageUploadActive,
            isRefreshing: store.loadState == .loading || store.isRefreshing,
            isWebDashboardAvailable: PrivateUsageWebConnection.dashboardURL() != nil,
            onOpenWebDashboard: openWebDashboard,
            onRefresh: refreshLocalTokenData,
            onOpenSettings: settingsAction
        ) {
            serviceStatusButton
        }
    }

    private var limitsPresentation: TokenMeteringDashboardLimitsPresentation {
        TokenMeteringDashboardLimitsPresentation(
            snapshots: visibleLimitSnapshots,
            tools: visibleLimitTools,
            language: currentLanguage
        )
    }
}

/// While the empty-state guide floats over the dashboard, the content behind
/// it stays visible as a muted preview and cannot be operated.
private struct EmptyDashboardDimming: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isActive ? 0.58 : 1)
            .saturation(isActive ? 0.55 : 1)
            .blur(radius: isActive ? 0.4 : 0)
            .disabled(isActive)
            .accessibilityHidden(isActive)
    }
}

extension TokenMeteringDashboardView {
    private func openWebDashboard() {
        guard let url = PrivateUsageWebConnection.dashboardURL() else {
            return
        }

        NSWorkspace.shared.open(url)
    }

    private func syncAliasText(for sessionID: String?) {
        aliasText = sessionID.flatMap { settings.tokenUsageLocalAliases[$0] } ?? ""
    }

    private func syncOnboardingPreviewFromSettings() {
        store.setOnboardingPreviewEnabled(
            SpillBuildOptions.developerOptionsEnabled
                && settings.tokenUsageDashboardOnboardingPreviewEnabled
        )
    }

    /// The sidebar limits honor the same tool-hiding setting as every other
    /// dashboard surface: hidden tools contribute no readings.
    private var visibleLimitSnapshots: [TokenUsageLimitSnapshot] {
        let visibleTools = visibleLimitTools
        return limitSnapshots.filter { visibleTools.contains($0.aiTool) }
    }

    /// Every tool the user has not hidden, whether or not a reading exists for
    /// it, so a tool never blinks out when its source goes quiet.
    private var visibleLimitTools: Set<TokenUsageAITool> {
        TokenUsageDashboardToolVisibility.visibleTools(
            hiddenTools: settings.hiddenTokenUsageAITools
        )
    }

    private func syncVisibleAITools() {
        refreshLocalAIStatus()
        store.setVisibleAITools(
            TokenUsageDashboardToolVisibility.visibleTools(
                hiddenTools: settings.hiddenTokenUsageAITools
            )
        )
    }

    private func refreshLocalAIStatus() {
        aiStatusStore.setEnabledKinds(
            TokenMeteringToolAvailability.supportedLocalToolKindSet
                .subtracting(settings.hiddenLocalAIToolKinds)
        )
        aiStatusStore.refreshInBackground()
    }

    private func scheduleVisibleAIToolsSync() {
        guard syncsVisibleAITools else {
            return
        }

        visibleAIToolsSyncTask?.cancel()
        visibleAIToolsSyncTask = Task { @MainActor in
            await Task.yield()
            guard !Task.isCancelled else {
                return
            }

            visibleAIToolsSyncTask = nil
            syncVisibleAITools()
        }
    }

    private func installAIToolVisibilityObserver() {
        guard aiToolVisibilityObserver == nil else {
            return
        }

        aiToolVisibilityObserver = DistributedNotificationCenter.default().addObserver(
            forName: SpillSettings.aiToolVisibilityDidChangeNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                settings.reloadAIToolVisibilityFromDefaults()
                scheduleVisibleAIToolsSync()
            }
        }
    }

    private func removeAIToolVisibilityObserver() {
        guard let aiToolVisibilityObserver else {
            return
        }
        DistributedNotificationCenter.default().removeObserver(aiToolVisibilityObserver)
        self.aiToolVisibilityObserver = nil
    }

    private var serviceStatusButton: some View {
        CloudServiceStatusButton(
            state: serviceStatusControlState,
            appLanguage: settings.appLanguage,
            height: 28,
            fontSize: 10,
            horizontalPadding: 9
        ) {
            openServiceStatusDetails()
        }
        .popover(isPresented: $isServiceStatusPresented, arrowEdge: .top) {
            CloudServiceStatusDashboardView(store: cloudServiceStatusStore)
        }
    }
}

extension TokenMeteringDashboardView {
    private func refreshLocalTokenData() {
        refreshAction()
        if syncsVisibleAITools {
            syncVisibleAITools()
        } else {
            refreshLocalAIStatus()
        }
        store.refreshAsync()
    }

    private func openServiceStatusDetails() {
        isServiceStatusPresented = true
        refreshServerStatus()
    }

    private func refreshServerStatus(force: Bool = false) {
        cloudServiceStatusStore.refreshIfNeeded(force: force)
    }

    private var serviceStatusControlState: CloudServiceStatusControlState {
        CloudServiceStatusPresentation.controlState(
            snapshot: cloudServiceStatusStore.snapshot,
            isLoading: cloudServiceStatusStore.isLoading,
            appLanguage: settings.appLanguage
        )
    }
}

extension TokenMeteringDashboardView {
    private var hasAnyDashboardEvents: Bool {
        store.hasDashboardEvents
    }

    // Scope toggles keep showing the applied snapshot (whose scope drives every
    // rendered number, including the headline) until the rebuilt snapshot lands,
    // so no placeholder pass is needed for the transition.
    private var isDashboardLoading: Bool {
        store.loadState == .idle || store.loadState == .loading
    }

    private var showsEmptyDashboardOverlay: Bool {
        guard aiStatusStore.statuses.isEmpty else {
            return false
        }

        guard !hasAnyDashboardEvents else {
            return false
        }

        switch store.loadState {
        case .loaded, .previewingEmpty:
            return true
        case .idle, .loading:
            return false
        }
    }

    private var showsDashboardPlaceholder: Bool {
        isDashboardLoading || showsEmptyDashboardOverlay
    }

    private var emptyDashboardGuide: some View {
        TokenMeteringDashboardOnboardingGuide(
            language: currentLanguage,
            showsDeveloperOptions: store.isOnboardingPreviewEnabled && SpillBuildOptions.developerOptionsEnabled,
            settingsAction: settingsAction,
            developerOptionsAction: developerOptionsAction
        )
    }

    private func requestClear(_ scope: TokenUsageClearScope) {
        guard SpillBuildOptions.developerOptionsEnabled else {
            return
        }
        let preview = store.clearPreview(for: scope)
        guard preview.hasEvents else {
            return
        }
        pendingClearRequest = TokenUsageClearRequest(scope: scope, preview: preview)
    }

    private var isPrivateUsageUploadActive: Bool {
        PrivateUsageUploadFeatureAvailability.isEnabledInCurrentBuild
            && settings.privateUsageUploadEnabled
    }
}
