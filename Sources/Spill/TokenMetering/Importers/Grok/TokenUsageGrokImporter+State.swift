import Foundation

extension TokenUsageGrokImporter {
    /// Per-session checkpoint, keyed by a hash of the session id. Only file
    /// metadata and opaque span signatures are kept, never paths or content.
    struct TrackedSession: Codable, Equatable {
        var modifiedAt: TimeInterval = 0
        var size: Int = 0
        var spans: [String: String] = [:]

        enum CodingKeys: String, CodingKey {
            case modifiedAt = "modified_at"
            case size
            case spans
        }
    }

    struct State: Codable, Equatable {
        static let currentSchemaVersion = 1
        var schemaVersion = State.currentSchemaVersion
        var sessions: [String: TrackedSession] = [:]

        enum CodingKeys: String, CodingKey {
            case schemaVersion = "schema_version"
            case sessions
        }
    }

    static let maximumTrackedSessions = 2_000

    static func defaultSessionsDirectory(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        let grokHome = environment["GROK_HOME"].flatMap { $0.isEmpty ? nil : $0 }
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".grok", isDirectory: true)
        return grokHome.appendingPathComponent("sessions", isDirectory: true)
    }

    static func defaultStateURL() -> URL {
        AppDirectories.spillApplicationSupportDirectory()
            .appendingPathComponent("token-metering", isDirectory: true)
            .appendingPathComponent("session-state", isDirectory: true)
            .appendingPathComponent("grok-active-importer-state.json")
    }

    static func defaultLabelTimelineURL() -> URL {
        AppDirectories.spillApplicationSupportDirectory()
            .appendingPathComponent("token-metering", isDirectory: true)
            .appendingPathComponent("label-context", isDirectory: true)
            .appendingPathComponent("grok-timeline.jsonl")
    }

    func loadState() -> State {
        guard let data = try? Data(contentsOf: stateURL),
              let state = try? JSONDecoder().decode(State.self, from: data),
              state.schemaVersion == State.currentSchemaVersion
        else {
            return State()
        }
        return state
    }

    func saveState(_ state: State) {
        var state = state
        if state.sessions.count > Self.maximumTrackedSessions {
            let kept = state.sessions.sorted { $0.value.modifiedAt > $1.value.modifiedAt }
                .prefix(Self.maximumTrackedSessions)
            state.sessions = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
        }
        guard let data = try? JSONEncoder().encode(state) else { return }
        _ = try? TokenUsageStore.createPrivateDirectoryIfNeeded(at: stateURL.deletingLastPathComponent())
        try? data.write(to: stateURL, options: .atomic)
        try? fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stateURL.path)
    }

    /// Safe task/stage labels written by `--label grok`; anything else falls
    /// back to uncategorized/summarize.
    func readLabelTimeline() -> TokenUsageClaudeCodeImporter.LabelTimeline {
        guard let text = try? String(contentsOf: labelTimelineURL, encoding: .utf8) else {
            return TokenUsageClaudeCodeImporter.LabelTimeline(entries: [])
        }
        let entries = text.split(separator: "\n").compactMap { line -> TokenUsageClaudeCodeImporter.LabelTimeline.Entry? in
            guard let data = line.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return nil }
            if let tool = object["ai_tool"] as? String, !tool.isEmpty, tool != "unknown", tool != "grok" {
                return nil
            }
            let taskType = (object["task_type"] as? String).flatMap(TokenUsageTaskType.init(rawValue:))
            let stage = (object["stage"] as? String).flatMap(TokenUsageStage.init(rawValue:))
            guard taskType != nil || stage != nil,
                  let updatedAt = Self.parseDate(object["updated_at"]),
                  let expiresAt = Self.parseDate(object["expires_at"])
            else { return nil }
            let projectID = (object["project_id"] as? String)
                .flatMap { $0.range(of: #"^[A-Za-z0-9_-]{6,64}$"#, options: .regularExpression) != nil ? $0 : nil }
                ?? "project_global"
            return .init(taskType: taskType, stage: stage, projectID: projectID, updatedAt: updatedAt, expiresAt: expiresAt)
        }
        return TokenUsageClaudeCodeImporter.LabelTimeline(entries: entries)
    }
}
