import Foundation

final class TokenUsageCollectorCoordinator: TokenUsageExternalCollecting, @unchecked Sendable {
    private enum PostPassAction {
        case runAgain
        case finish([@Sendable () -> Void])
    }

    typealias AntigravityImportRunner = (
        TokenUsageStore,
        Date,
        @escaping () -> Bool
    ) -> TokenUsageAntigravityImportSummary
    // Claude uses byte-offset cursors inside transcript files, so collection can
    // scan all known sessions while importing only newly appended turns.
    typealias ClaudeCodeImportRunner = (
        TokenUsageStore,
        @escaping () -> Bool
    ) -> TokenUsageClaudeCodeImportSummary
    // Grok Build rewrites one usage.json ledger per session; the importer
    // re-reads only ledgers whose size or modification time changed.
    typealias GrokImportRunner = (
        TokenUsageStore,
        @escaping () -> Bool
    ) -> TokenUsageGrokImportSummary
    typealias FinalizationBoundaryHook = @Sendable () -> Void
    typealias LimitCaptureRunner = () -> Void
    typealias CancellableLimitCaptureRunner = (@escaping () -> Bool) -> Void

    static let collectionDidFinishNotification = Notification.Name("app.spill.token-usage-collector.collection-did-finish")

    /// Reasons tied to an explicit user action or a correctness-critical read.
    /// These bypass the per-importer pacing floor; periodic timer reasons
    /// (`dashboard_refresh`, `menu_bar_status`) do not, so back-to-back timer
    /// requests coalesce into inbox drains instead of full importer re-runs.
    static let importerForcingReasons: Set<String> = [
        "app_launch",
        "panel_open",
        "manual_refresh",
        "private_usage_upload",
        "tool_activity",
    ]

    private let store: TokenUsageStore
    private let antigravityImportRunner: AntigravityImportRunner
    private let antigravityActivityDateProvider: () -> Date?
    private let claudeCodeImportRunner: ClaudeCodeImportRunner
    private let grokImportRunner: GrokImportRunner
    private let antigravityLookbackInterval: TimeInterval
    private let activeImporterMinimumInterval: TimeInterval
    private let now: () -> Date
    private let finalizationBoundaryHook: FinalizationBoundaryHook?
    private let queue = DispatchQueue(label: "app.spill.token-usage-collector")
    private let lock = NSLock()
    private var isCollecting = false
    private var hasPendingRequest = false
    private var pendingRequestForcesImporters = false
    private var currentRequestForcesImporters = false
    private let codexLimitCaptureRunner: LimitCaptureRunner
    private let claudeLimitCaptureRunner: LimitCaptureRunner
    private let antigravityLimitCaptureRunner: CancellableLimitCaptureRunner
    private var enabledTools: Set<TokenUsageAITool>
    private var lastAntigravityImportAt: Date?
    private var lastObservedAntigravityActivityAt: Date?
    private var lastAntigravityImportedEventsAt: Date?
    private var lastClaudeCodeImportAt: Date?
    private var lastGrokImportAt: Date?
    private var lastCodexLimitCaptureAt: Date?
    private var lastClaudeLimitCaptureAt: Date?
    private var lastAntigravityLimitCaptureAt: Date?
    private var isStopping = false
    private var collectionCompletionHandlers: [@Sendable () -> Void] = []
    private var activityTimer: DispatchSourceTimer?
    private var eventsDidChangeObserver: NSObjectProtocol?

    init(
        store: TokenUsageStore,
        antigravityImportRunner: AntigravityImportRunner? = nil,
        antigravityActivityDateProvider: (() -> Date?)? = nil,
        antigravityLookbackInterval: TimeInterval = 24 * 60 * 60,
        claudeCodeImportRunner: ClaudeCodeImportRunner? = nil,
        grokImportRunner: GrokImportRunner? = nil,
        activeImporterMinimumInterval: TimeInterval = TokenMeteringRefreshPolicy.activeImporterMinimumInterval,
        now: @escaping () -> Date = Date.init,
        finalizationBoundaryHook: FinalizationBoundaryHook? = nil,
        codexLimitCaptureRunner: LimitCaptureRunner? = nil,
        claudeLimitCaptureRunner: LimitCaptureRunner? = nil,
        antigravityLimitCaptureRunner: CancellableLimitCaptureRunner? = nil,
        enabledTools: Set<TokenUsageAITool> = TokenMeteringToolAvailability.supportedTools
    ) {
        self.activeImporterMinimumInterval = activeImporterMinimumInterval
        self.now = now
        self.finalizationBoundaryHook = finalizationBoundaryHook
        self.enabledTools = enabledTools
        let snapshotStore = TokenUsageLimitSnapshotStore()
        let codexCapture = TokenUsageCodexLimitCapture()
        let claudeCapture = TokenUsageClaudeLimitCapture()
        let claudeStatuslineCapture = TokenUsageClaudeStatuslineCapture()
        let antigravityCapture = TokenUsageAntigravityLimitCapture()
        self.antigravityLimitCaptureRunner = antigravityLimitCaptureRunner ?? { shouldCancel in
            antigravityCapture.captureLatestSnapshots(into: snapshotStore, shouldCancel: shouldCancel)
        }
        self.codexLimitCaptureRunner = codexLimitCaptureRunner ?? {
            codexCapture.captureLatestSnapshots(into: snapshotStore)
        }
        self.claudeLimitCaptureRunner = claudeLimitCaptureRunner ?? {
            claudeCapture.captureLatestSnapshots(into: snapshotStore)
            // The status-line source may be newer than Claude's client cache.
            claudeStatuslineCapture.captureLatestSnapshots(into: snapshotStore)
        }
        self.store = store
        if let antigravityImportRunner {
            self.antigravityImportRunner = antigravityImportRunner
            self.antigravityActivityDateProvider = antigravityActivityDateProvider ?? { nil }
        } else {
            let importer = TokenUsageAntigravityImporter()
            self.antigravityImportRunner = { store, startDate, shouldCancel in
                importer.importRecentEvents(
                    into: store,
                    since: startDate,
                    shouldCancel: shouldCancel
                )
            }
            self.antigravityActivityDateProvider = antigravityActivityDateProvider ?? {
                let startDate = now().addingTimeInterval(-antigravityLookbackInterval)
                return importer.discoverConversationDatabases(modifiedSince: startDate)
                    .map(\.modifiedAt)
                    .max()
            }
        }
        self.antigravityLookbackInterval = antigravityLookbackInterval
        if let claudeCodeImportRunner {
            self.claudeCodeImportRunner = claudeCodeImportRunner
        } else {
            let importer = TokenUsageClaudeCodeImporter()
            self.claudeCodeImportRunner = { store, shouldCancel in
                importer.importRecentSessions(
                    into: store,
                    shouldCancel: shouldCancel
                )
            }
        }
        if let grokImportRunner {
            self.grokImportRunner = grokImportRunner
        } else if antigravityImportRunner != nil || claudeCodeImportRunner != nil {
            // A caller that injects the other importers is a test harness; it
            // must not read the real ~/.grok sessions into its store.
            self.grokImportRunner = { _, _ in TokenUsageGrokImportSummary() }
        } else {
            let importer = TokenUsageGrokImporter()
            self.grokImportRunner = { store, shouldCancel in
                importer.importRecentSessions(into: store, shouldCancel: shouldCancel)
            }
        }
        let isLiveCoordinator = antigravityImportRunner == nil
            && claudeCodeImportRunner == nil
            && grokImportRunner == nil
            && codexLimitCaptureRunner == nil
            && claudeLimitCaptureRunner == nil
            && antigravityLimitCaptureRunner == nil
            && ProcessInfo.processInfo.environment["SPILL_SMOKE_TEST"] != "1"
        if isLiveCoordinator {
            startLiveActivityMonitoring()
        }
    }

    deinit {
        stop()
    }
}

extension TokenUsageCollectorCoordinator {
    func requestCollection(reason: String) {
        requestCollection(reason: reason, completion: nil)
    }

    func requestCollectionAndWait(reason: String) async {
        await withCheckedContinuation { continuation in
            requestCollection(reason: reason) {
                continuation.resume()
            }
        }
    }

    func requestCollection(reason: String, completion: (@Sendable () -> Void)?) {
        let forcesImporters = Self.importerForcingReasons.contains(reason)
        var completionToRun: (@Sendable () -> Void)?
        let shouldStart = lock.withLock {
            guard !isStopping else {
                completionToRun = completion
                return false
            }
            if let completion {
                collectionCompletionHandlers.append(completion)
            }
            if isCollecting {
                // Concurrent requests merge into one follow-up pass instead of
                // queueing one full re-run each; force-ness is sticky so a manual
                // request arriving mid-collection still gets a forced pass.
                hasPendingRequest = true
                pendingRequestForcesImporters = pendingRequestForcesImporters || forcesImporters
                return false
            }

            isCollecting = true
            currentRequestForcesImporters = forcesImporters
            return true
        }

        guard shouldStart else {
            completionToRun?()
            return
        }

        queue.async { [weak self] in
            self?.runCollectionLoop()
        }
    }

    func stop() {
        let (timer, observer) = lock.withLock { () -> (DispatchSourceTimer?, NSObjectProtocol?) in
            isStopping = true
            hasPendingRequest = false
            let currentTimer = activityTimer
            let currentObserver = eventsDidChangeObserver
            activityTimer = nil
            eventsDidChangeObserver = nil
            return (currentTimer, currentObserver)
        }
        timer?.cancel()
        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func setEnabledTools(_ tools: Set<TokenUsageAITool>) {
        lock.withLock {
            let newlyEnabled = tools.subtracting(enabledTools)
            enabledTools = tools
            if newlyEnabled.contains(.antigravity) {
                lastAntigravityImportAt = nil
                lastObservedAntigravityActivityAt = nil
                lastAntigravityImportedEventsAt = nil
                lastAntigravityLimitCaptureAt = nil
            }
            if newlyEnabled.contains(.claude) {
                lastClaudeCodeImportAt = nil
                lastClaudeLimitCaptureAt = nil
            }
            if newlyEnabled.contains(.codex) { lastCodexLimitCaptureAt = nil }
            if newlyEnabled.contains(.grok) { lastGrokImportAt = nil }
        }
    }
}

extension TokenUsageCollectorCoordinator {
    private func runCollectionLoop() {
        while true {
            guard !shouldStop else {
                finishCollection()
                return
            }

            // Drain app-owned queued inbox events (Stop hook writes, history imports).
            // AGY and Claude Code use native active importers that write directly to
            // the store, so they do not produce inbox files. Grok Build does the same.
            drainQueuedInbox()

            guard !shouldStop else {
                finishCollection()
                return
            }

            runAntigravityActiveImporter()

            guard !shouldStop else {
                finishCollection()
                return
            }

            runClaudeCodeActiveImporter()

            guard !shouldStop else {
                finishCollection()
                return
            }

            runGrokActiveImporter()

            guard !shouldStop else {
                finishCollection()
                return
            }

            runCodexLimitCapture()
            runClaudeLimitCapture()
            runAntigravityLimitCapture()

            let postPassAction = lock.withLock {
                if !isStopping, hasPendingRequest {
                    hasPendingRequest = false
                    currentRequestForcesImporters = pendingRequestForcesImporters
                    pendingRequestForcesImporters = false
                    return PostPassAction.runAgain
                }

                return PostPassAction.finish(prepareToFinishCollectionLocked())
            }

            switch postPassAction {
            case .runAgain:
                continue
            case let .finish(completions):
                finalizationBoundaryHook?()
                completeCollection(completions)
                return
            }
        }
    }
}

extension TokenUsageCollectorCoordinator {
    private func runAntigravityActiveImporter() {
        guard isToolEnabled(.antigravity) else { return }
        let latestActivity = antigravityActivityDateProvider()
        guard shouldRunImporter(lastImportAt: \.lastAntigravityImportAt)
                || hasNewerAntigravityActivity(latestActivity)
        else {
            return
        }
        let startDate = now().addingTimeInterval(-antigravityLookbackInterval)
        let summary = antigravityImportRunner(store, startDate) { [weak self] in
            guard let self else { return true }
            return self.shouldStop || !self.isToolEnabled(.antigravity)
        }
        let finishedAt = now()
        lock.withLock {
            lastAntigravityImportAt = finishedAt
            if let latestActivity {
                lastObservedAntigravityActivityAt = max(
                    lastObservedAntigravityActivityAt ?? .distantPast,
                    latestActivity
                )
            }
            if summary.importedEvents > 0 || summary.parsedUsageEvents > 0 {
                lastAntigravityImportedEventsAt = finishedAt
            }
        }
    }

    private func runClaudeCodeActiveImporter() {
        guard isToolEnabled(.claude) else { return }
        guard shouldRunImporter(lastImportAt: \.lastClaudeCodeImportAt) else {
            return
        }
        _ = claudeCodeImportRunner(store) { [weak self] in
            guard let self else { return true }
            return self.shouldStop || !self.isToolEnabled(.claude)
        }
        lock.withLock { lastClaudeCodeImportAt = now() }
    }

    private func runGrokActiveImporter() {
        guard isToolEnabled(.grok) else { return }
        guard shouldRunImporter(lastImportAt: \.lastGrokImportAt) else {
            return
        }
        _ = grokImportRunner(store) { [weak self] in
            guard let self else { return true }
            return self.shouldStop || !self.isToolEnabled(.grok)
        }
        lock.withLock { lastGrokImportAt = now() }
    }

    /// Reads the newest Codex rate-limit snapshots (a handful of tail reads)
    /// on the same pacing as the importers, so limit gauges refresh with the
    /// data they sit beside.
    private func runCodexLimitCapture() {
        guard isToolEnabled(.codex) else { return }
        guard shouldRunImporter(lastImportAt: \.lastCodexLimitCaptureAt) else {
            return
        }
        codexLimitCaptureRunner()
        lock.withLock { lastCodexLimitCaptureAt = now() }
    }

    private func runClaudeLimitCapture() {
        guard isToolEnabled(.claude) else { return }
        guard shouldRunImporter(lastImportAt: \.lastClaudeLimitCaptureAt) else { return }
        claudeLimitCaptureRunner()
        lock.withLock { lastClaudeLimitCaptureAt = now() }
    }

    private func runAntigravityLimitCapture() {
        guard !shouldStop, isToolEnabled(.antigravity),
              shouldRunImporter(lastImportAt: \.lastAntigravityLimitCaptureAt)
                || hasUncapturedAntigravityEvents()
        else { return }
        antigravityLimitCaptureRunner { [weak self] in
            guard let self else { return true }
            return self.shouldStop || !self.isToolEnabled(.antigravity)
        }
        lock.withLock { lastAntigravityLimitCaptureAt = now() }
    }

    private func hasNewerAntigravityActivity(_ latestActivity: Date?) -> Bool {
        guard let latestActivity else { return false }
        return lock.withLock {
            guard let observed = lastObservedAntigravityActivityAt else { return true }
            return latestActivity > observed
        }
    }

    private func hasUncapturedAntigravityEvents() -> Bool {
        lock.withLock {
            guard let importedAt = lastAntigravityImportedEventsAt else { return false }
            guard let capturedAt = lastAntigravityLimitCaptureAt else { return true }
            return importedAt >= capturedAt
        }
    }

    private func startLiveActivityMonitoring() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + .seconds(15), repeating: .seconds(15))
        timer.setEventHandler { [weak self] in
            self?.pollToolActivityIfNeeded()
        }
        let observer = NotificationCenter.default.addObserver(
            forName: TokenUsageStore.eventsDidChangeNotification,
            object: store,
            queue: nil
        ) { [weak self] _ in
            self?.scheduleCodexLimitRefreshAfterStoreChange()
        }
        lock.withLock {
            activityTimer = timer
            eventsDidChangeObserver = observer
        }
        timer.resume()
    }

    func pollToolActivityIfNeeded() {
        guard !shouldStop, isToolEnabled(.antigravity) else { return }
        let latestActivity = antigravityActivityDateProvider()
        guard hasNewerAntigravityActivity(latestActivity) else { return }
        requestCollection(reason: "dashboard_refresh")
    }

    private func scheduleCodexLimitRefreshAfterStoreChange() {
        queue.async { [weak self] in
            guard let self, !self.shouldStop, self.isToolEnabled(.codex) else { return }
            let canCapture = self.lock.withLock { () -> Bool in
                if let last = self.lastCodexLimitCaptureAt,
                   self.now().timeIntervalSince(last) < 5 {
                    return false
                }
                self.lastCodexLimitCaptureAt = self.now()
                return true
            }
            guard canCapture else { return }
            self.codexLimitCaptureRunner()
        }
    }

    private func isToolEnabled(_ tool: TokenUsageAITool) -> Bool {
        lock.withLock { enabledTools.contains(tool) }
    }

    /// Timer-paced requests run an importer only after its minimum interval has
    /// elapsed; the inbox drain above stays unthrottled, so hook-written events
    /// keep importing immediately. Forced reasons always run every importer.
    private func shouldRunImporter(
        lastImportAt: KeyPath<TokenUsageCollectorCoordinator, Date?>
    ) -> Bool {
        lock.withLock {
            if currentRequestForcesImporters {
                return true
            }
            guard let lastRunDate = self[keyPath: lastImportAt] else {
                return true
            }
            let elapsed = now().timeIntervalSince(lastRunDate)
            return elapsed < 0 || elapsed >= activeImporterMinimumInterval
        }
    }

    private func drainQueuedInbox() {
        guard !shouldStop else {
            return
        }
        store.drainQueuedEventsWithoutLoading(
            scheduleFollowUpDrain: { [weak self] in
                guard let self, !self.shouldStop else { return }
                queue.asyncAfter(deadline: .now() + .milliseconds(25)) { [weak self] in
                    guard let self, !self.shouldStop else { return }
                    self.drainQueuedInbox()
                }
            }
        )
    }

    private var shouldStop: Bool {
        lock.withLock { isStopping }
    }

    private func finishCollection() {
        let completions = lock.withLock {
            prepareToFinishCollectionLocked()
        }
        completeCollection(completions)
    }

    /// Must be called while holding `lock`. Detaching the current completion
    /// batch in the same critical section as the idle transition prevents a
    /// newly accepted request from being cleared or completed by the old pass.
    private func prepareToFinishCollectionLocked() -> [@Sendable () -> Void] {
        isCollecting = false
        hasPendingRequest = false
        pendingRequestForcesImporters = false
        currentRequestForcesImporters = false
        let completions = collectionCompletionHandlers
        collectionCompletionHandlers.removeAll()
        return completions
    }

    private func completeCollection(_ completions: [@Sendable () -> Void]) {
        for completion in completions {
            completion()
        }
        NotificationCenter.default.post(name: Self.collectionDidFinishNotification, object: self)
    }
}
