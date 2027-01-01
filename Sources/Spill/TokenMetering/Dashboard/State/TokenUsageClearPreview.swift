import Foundation

struct TokenUsageClearPreview: Equatable {
    let scopeTitle: String
    let eventCount: Int
    let totalTokens: Int
    var scope: TokenUsageClearScope = .all
    /// The records counted above; confirming deletes exactly these, even if the
    /// day, the year or the selection has moved on since. Empty for `.all`.
    var spanIDs: Set<String> = []

    var hasEvents: Bool {
        eventCount > 0
    }
}
