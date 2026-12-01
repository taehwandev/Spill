import CryptoKit
import Foundation

/// Native active importer for Grok Build. Grok persists exact per-turn token
/// usage in each session's `usage.json`; this reads changed ledgers, turns each
/// turn (per model) into a token-only event, and re-emits a turn under the same
/// span only when Grok rewrites its counts. No Grok hook is involved.
final class TokenUsageGrokImporter: @unchecked Sendable {
    let sessionsDirectoryURL: URL
    let stateURL: URL
    let labelTimelineURL: URL
    let fileManager: FileManager
    private let lock = NSLock()

    init(
        sessionsDirectoryURL: URL = TokenUsageGrokImporter.defaultSessionsDirectory(),
        stateURL: URL = TokenUsageGrokImporter.defaultStateURL(),
        labelTimelineURL: URL = TokenUsageGrokImporter.defaultLabelTimelineURL(),
        fileManager: FileManager = .default
    ) {
        self.sessionsDirectoryURL = sessionsDirectoryURL
        self.stateURL = stateURL
        self.labelTimelineURL = labelTimelineURL
        self.fileManager = fileManager
    }

    func importRecentSessions(
        into store: TokenUsageStore,
        shouldCancel: () -> Bool = { false }
    ) -> TokenUsageGrokImportSummary {
        lock.withLock { runImport(into: store, shouldCancel: shouldCancel) }
    }

    private func runImport(into store: TokenUsageStore, shouldCancel: () -> Bool) -> TokenUsageGrokImportSummary {
        var summary = TokenUsageGrokImportSummary()
        var state = loadState()
        let ledgers = discoverSessionLedgers()
        summary.scannedSessions = ledgers.count
        let changed = ledgers.filter { ledger in
            let tracked = state.sessions[Self.opaqueHash(ledger.sessionID)]
            return tracked?.modifiedAt != ledger.modifiedAt.timeIntervalSince1970 || tracked?.size != ledger.size
        }
        guard !changed.isEmpty else { return summary }
        let childSessions = subagentSessionIDs(in: ledgers)
        let labels = readLabelTimeline()

        for ledger in changed {
            guard !shouldCancel() else { break }
            let key = Self.opaqueHash(ledger.sessionID)
            var tracked = state.sessions[key] ?? TrackedSession()
            let sessionDirectory = ledger.usageURL.deletingLastPathComponent()
            if childSessions.contains(ledger.sessionID) || Self.isSubagentSummary(sessionDirectory: sessionDirectory) {
                summary.skippedSubagentSessions += 1
            } else if let data = try? Data(contentsOf: ledger.usageURL),
                      let ledgerRecords = Self.parseLedger(data: data, fallbackSessionID: ledger.sessionID) {
                summary.changedSessions += 1
                summary.unsupportedTurns += ledgerRecords.unsupportedTurns
                let cutoff = Self.inheritedHistoryCutoff(sessionDirectory: sessionDirectory)
                let pending = pendingEvents(
                    ledgerRecords, tracked: tracked, cutoff: cutoff, labels: labels, summary: &summary
                )
                guard write(pending.map(\.event), to: store, summary: &summary) else { break }
                for item in pending { tracked.spans[item.event.spanID] = item.signature }
            } else {
                // Still being written or unreadable; retry on the next change.
                continue
            }
            tracked.modifiedAt = ledger.modifiedAt.timeIntervalSince1970
            tracked.size = ledger.size
            state.sessions[key] = tracked
        }
        saveState(state)
        return summary
    }

    private func pendingEvents(
        _ ledger: ParsedLedger,
        tracked: TrackedSession,
        cutoff: Date?,
        labels: TokenUsageClaudeCodeImporter.LabelTimeline,
        summary: inout TokenUsageGrokImportSummary
    ) -> [(event: TokenUsageEvent, signature: String)] {
        summary.parsedTurnRecords += ledger.records.count
        var pending = [(event: TokenUsageEvent, signature: String)]()
        for record in ledger.records {
            if let cutoff, record.endedAt < cutoff {
                summary.skippedInheritedRecords += 1
                continue
            }
            let spanID = "span_grok_" + Self.opaqueHash(record.identity)
            guard tracked.spans[spanID] != record.amounts.signature else {
                summary.skippedUnchangedRecords += 1
                continue
            }
            let label = labels.label(for: record.endedAt)
            let event = Self.event(for: record, sessionID: ledger.sessionID, spanID: spanID, label: label)
            pending.append((event, record.amounts.signature))
        }
        return pending
    }

    private func write(
        _ events: [TokenUsageEvent],
        to store: TokenUsageStore,
        summary: inout TokenUsageGrokImportSummary
    ) -> Bool {
        guard !events.isEmpty else { return true }
        do {
            _ = try store.appendEventsWithoutLoading(events)
            summary.importedEvents += events.count
            return true
        } catch {
            summary.failedToWriteEvents = true
            return false
        }
    }

    static func event(
        for record: TurnRecord,
        sessionID: String,
        spanID: String,
        label: TokenUsageClaudeCodeImporter.EventLabel
    ) -> TokenUsageEvent {
        let amounts = record.amounts
        return TokenUsageEvent(
            schemaVersion: 1,
            deviceID: "device_local",
            projectID: label.projectID,
            artifactID: "artifact_grok",
            runID: "run_" + opaqueHash("grok:\(sessionID)"),
            spanID: spanID,
            aiTool: .grok,
            taskType: label.taskType,
            stage: label.stage,
            model: safeModel(record.model),
            inputTokens: amounts.inputTokens,
            outputTokens: amounts.outputTokens,
            totalTokens: amounts.inputTokens + amounts.outputTokens,
            tokenBreakdown: TokenUsageBreakdown(
                system: 0, user: 0, history: 0, repoContext: 0, toolOutput: 0,
                generatedOutput: amounts.outputTokens, unknown: amounts.inputTokens
            ),
            tokenAccounting: TokenUsageAccounting(
                uncachedInputTokens: amounts.uncachedInputTokens,
                cacheCreationInputTokens: amounts.cacheCreationInputTokens,
                cacheReadInputTokens: amounts.cacheReadInputTokens,
                reasoningOutputTokens: amounts.reasoningOutputTokens
            ),
            latencyMS: 0,
            createdAt: ISO8601DateFormatter.tokenUsage.string(from: record.endedAt)
        )
    }

    static func opaqueHash(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined().prefix(24).description
    }

    static func safeModel(_ value: String) -> String {
        value.range(of: #"^[A-Za-z0-9_.:-]{2,80}$"#, options: .regularExpression) != nil ? value : "grok-unknown"
    }
}
