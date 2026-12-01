import Foundation

/// Finds `~/.grok/sessions/<url-encoded-cwd>/<session-id>/usage.json` ledgers.
/// Only file metadata and the small `summary.json` / `subagents/*/meta.json`
/// identity fields are read here; transcripts and prompts are never opened.
extension TokenUsageGrokImporter {
    struct SessionLedger {
        let sessionID: String
        let usageURL: URL
        let modifiedAt: Date
        let size: Int
    }

    func discoverSessionLedgers() -> [SessionLedger] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .contentModificationDateKey, .fileSizeKey]
        guard let groups = try? fileManager.contentsOfDirectory(
            at: sessionsDirectoryURL, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var ledgers = [SessionLedger]()
        for group in groups where Self.isDirectory(group) {
            guard let sessions = try? fileManager.contentsOfDirectory(
                at: group, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]
            ) else { continue }
            for sessionDirectory in sessions where Self.isDirectory(sessionDirectory) {
                guard let sessionID = Self.safeSessionID(sessionDirectory.lastPathComponent) else { continue }
                let usageURL = sessionDirectory.appendingPathComponent("usage.json")
                guard let values = try? usageURL.resourceValues(forKeys: keys),
                      values.isDirectory == false,
                      let modifiedAt = values.contentModificationDate
                else { continue }
                ledgers.append(SessionLedger(
                    sessionID: sessionID, usageURL: usageURL, modifiedAt: modifiedAt, size: values.fileSize ?? 0
                ))
            }
        }
        return ledgers.sorted { $0.modifiedAt < $1.modifiedAt }
    }

    /// Child sessions a parent spawned as subagents. Grok's turn ledger already
    /// counts finished subagents in the parent turn, so importing the child's
    /// own ledger too would count those tokens twice.
    func subagentSessionIDs(in ledgers: [SessionLedger]) -> Set<String> {
        var childIDs = Set<String>()
        for ledger in ledgers {
            let sessionDirectory = ledger.usageURL.deletingLastPathComponent()
            let subagents = sessionDirectory.appendingPathComponent("subagents", isDirectory: true)
            guard let entries = try? fileManager.contentsOfDirectory(
                at: subagents, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
            ) else { continue }
            for entry in entries {
                if let id = Self.safeSessionID(entry.lastPathComponent) {
                    childIDs.insert(id)
                }
                let meta = entry.appendingPathComponent("meta.json")
                guard let object = Self.smallJSONObject(at: meta) else { continue }
                for (key, value) in object where key.lowercased().contains("session") {
                    if let text = value as? String, let id = Self.safeSessionID(text) {
                        childIDs.insert(id)
                    }
                }
            }
        }
        return childIDs
    }

    /// Turns a fork or restore inherited from its parent end before the new
    /// session was created; those turns are already counted in the parent.
    static func inheritedHistoryCutoff(sessionDirectory: URL) -> Date? {
        guard let summary = smallJSONObject(at: sessionDirectory.appendingPathComponent("summary.json")),
              let parent = summary["parent_session_id"] as? String, !parent.isEmpty
        else { return nil }
        return parseDate(summary["created_at"])
    }

    static func isSubagentSummary(sessionDirectory: URL) -> Bool {
        guard let summary = smallJSONObject(at: sessionDirectory.appendingPathComponent("summary.json")),
              let kind = summary["session_kind"] as? String
        else { return false }
        return kind.lowercased().contains("subagent")
    }

    static func smallJSONObject(at url: URL, maximumBytes: Int = 1 << 20) -> [String: Any]? {
        guard let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
              let size = values.fileSize, size <= maximumBytes,
              let data = try? Data(contentsOf: url)
        else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }
}
