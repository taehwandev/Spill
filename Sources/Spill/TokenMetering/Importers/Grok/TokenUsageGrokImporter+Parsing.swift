import Foundation

/// Reads Grok Build's per-session `usage.json` ledger (the file `grok usage
/// <session-id>` prints). Only exact runtime-reported counts become records; a
/// turn without token fields is skipped, never estimated.
extension TokenUsageGrokImporter {
    struct UsageAmounts: Equatable {
        let inputTokens: Int
        let outputTokens: Int
        let uncachedInputTokens: Int
        let cacheReadInputTokens: Int
        let cacheCreationInputTokens: Int
        let reasoningOutputTokens: Int

        var signature: String {
            [inputTokens, outputTokens, uncachedInputTokens, cacheReadInputTokens,
             cacheCreationInputTokens, reasoningOutputTokens].map(String.init).joined(separator: ":")
        }
    }

    struct TurnRecord: Equatable {
        /// Stable per session, turn and model, so a corrected turn keeps its span.
        let identity: String
        let model: String
        let endedAt: Date
        let amounts: UsageAmounts
    }

    struct ParsedLedger {
        let sessionID: String
        let records: [TurnRecord]
        let unsupportedTurns: Int
    }

    static func parseLedger(data: Data, fallbackSessionID: String) -> ParsedLedger? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let sessionID = (root["sessionId"] as? String).flatMap(safeSessionID) ?? fallbackSessionID
        let fallbackDate = parseDate(root["updatedAt"]) ?? Date()
        let session = root["session"] as? [String: Any]
        let sessionModel = firstString(session, ["primaryModelId", "model", "modelId"])
        let turns = root["turns"] as? [Any] ?? []

        var records = [TurnRecord]()
        var unsupported = 0
        for (index, element) in turns.enumerated() {
            guard let turn = element as? [String: Any] else {
                unsupported += 1
                continue
            }
            let turnRecords = turnRecords(
                forTurn: turn,
                index: index,
                sessionID: sessionID,
                sessionModel: sessionModel,
                fallbackDate: fallbackDate
            )
            if turnRecords.isEmpty {
                unsupported += 1
            }
            records.append(contentsOf: turnRecords)
        }
        return ParsedLedger(sessionID: sessionID, records: records, unsupportedTurns: unsupported)
    }

    private static func turnRecords(
        forTurn turn: [String: Any],
        index: Int,
        sessionID: String,
        sessionModel: String?,
        fallbackDate: Date
    ) -> [TurnRecord] {
        let turnNumber = firstInt(turn, ["turnNumber", "turn", "turn_number"]) ?? index + 1
        let endedAt = parseDate(turn["endedAt"]) ?? parseDate(turn["updatedAt"]) ?? fallbackDate
        let base = "grok:\(sessionID):turn:\(turnNumber)"
        let turnModel = firstString(turn, ["primaryModelId", "model", "modelId"]) ?? sessionModel

        // A turn that used several models is split so each model keeps its own
        // exact counts; their sum is the turn total.
        if let modelUsage = turn["modelUsage"] as? [String: Any], !modelUsage.isEmpty {
            let perModel = modelUsage.keys.sorted().compactMap { model -> TurnRecord? in
                guard let usage = modelUsage[model] as? [String: Any],
                      let amounts = usageAmounts(usage)
                else { return nil }
                return TurnRecord(identity: "\(base):model:\(model)", model: model, endedAt: endedAt, amounts: amounts)
            }
            if !perModel.isEmpty {
                return perModel
            }
        }
        guard let amounts = usageAmounts(turn) else {
            return []
        }
        return [TurnRecord(identity: base, model: turnModel ?? "grok-unknown", endedAt: endedAt, amounts: amounts)]
    }

    /// Grok's ledger reports `inputTokens` including the cache buckets, with
    /// `totalTokens = inputTokens + outputTokens`. If a total instead equals
    /// input + cache + output, input was uncached and the buckets are added.
    static func usageAmounts(_ usage: [String: Any]) -> UsageAmounts? {
        let input = firstInt(usage, ["inputTokens", "input_tokens"])
        let output = firstInt(usage, ["outputTokens", "output_tokens"])
        guard input != nil || output != nil else {
            return nil
        }
        let inputTokens = input ?? 0
        let outputTokens = output ?? 0
        let cacheRead = firstInt(usage, ["cachedReadTokens", "cacheReadInputTokens", "cache_read_input_tokens"]) ?? 0
        let cacheCreation = firstInt(usage, ["cacheCreationTokens", "cacheCreationInputTokens", "cache_creation_input_tokens"]) ?? 0
        let reasoning = firstInt(usage, ["reasoningTokens", "reasoning_tokens"]) ?? 0
        let total = firstInt(usage, ["totalTokens", "total_tokens"])
        guard let cacheTokens = safeAdd(cacheRead, cacheCreation) else {
            return nil
        }

        let inputIncludesCache: Bool
        if let total, let uncachedTotal = safeSum([inputTokens, cacheTokens, outputTokens]),
           total == uncachedTotal, cacheTokens > 0 {
            inputIncludesCache = false
        } else {
            inputIncludesCache = inputTokens >= cacheTokens
        }
        let fullInput = inputIncludesCache ? inputTokens : safeAdd(inputTokens, cacheTokens)
        guard let fullInput, fullInput > 0 || outputTokens > 0 else {
            return nil
        }
        return UsageAmounts(
            inputTokens: fullInput,
            outputTokens: outputTokens,
            uncachedInputTokens: fullInput - cacheTokens,
            cacheReadInputTokens: cacheRead,
            cacheCreationInputTokens: cacheCreation,
            // Reasoning is part of output here; a value that is not cannot be
            // placed in the accounting split, so it is left out rather than guessed.
            reasoningOutputTokens: reasoning <= outputTokens ? reasoning : 0
        )
    }

    static func safeSessionID(_ value: String) -> String? {
        value.range(of: #"^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$"#, options: .regularExpression) != nil ? value : nil
    }

    static func parseDate(_ value: Any?) -> Date? {
        guard let text = value as? String, !text.isEmpty else {
            return nil
        }
        if let date = ISO8601DateFormatter.parseTokenUsageDate(from: text) {
            return date
        }
        return microsecondFormatter.date(from: text)
    }

    /// Grok writes six fractional digits (`2026-12-01T01:41:54.989579+00:00`).
    private static let microsecondFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSSSSXXXXX"
        return formatter
    }()

    private static func firstInt(_ object: [String: Any]?, _ keys: [String]) -> Int? {
        guard let object else { return nil }
        for key in keys {
            if let number = object[key] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() {
                let value = number.int64Value
                if value >= 0, Double(value) == number.doubleValue, value <= Int64(Int.max) {
                    return Int(value)
                }
            }
        }
        return nil
    }

    private static func firstString(_ object: [String: Any]?, _ keys: [String]) -> String? {
        guard let object else { return nil }
        for key in keys {
            if let value = object[key] as? String, !value.isEmpty {
                return value
            }
        }
        return nil
    }

    static func safeAdd(_ lhs: Int, _ rhs: Int) -> Int? {
        let (result, overflow) = lhs.addingReportingOverflow(rhs)
        return overflow ? nil : result
    }

    private static func safeSum(_ values: [Int]) -> Int? {
        values.reduce(Optional(0)) { partial, value in partial.flatMap { safeAdd($0, value) } }
    }
}
