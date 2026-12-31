import Foundation

struct TokenUsageDashboardToolFilter: Identifiable, Equatable {
    let tool: TokenUsageAITool?
    let title: String
    let detail: String
    let shareLabel: String?
    let isSelected: Bool
    /// Token total and record count on their own, for surfaces that do not
    /// show them as one line. Set on the All filter.
    var tokenValue: String?
    var eventCount: Int?
    /// This tool's part of the All total, from 0 to 1.
    var shareRatio: Double = 0

    var id: String {
        tool?.rawValue ?? "all"
    }
}
