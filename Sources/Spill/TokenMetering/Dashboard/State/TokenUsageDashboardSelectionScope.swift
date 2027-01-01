import Foundation

/// The choices the dashboard's titles are worded from. Numbers built for a different
/// scope must not be shown under those titles. A Work Item is not part of it: its
/// title comes from the snapshot itself, so the two cannot disagree.
struct TokenUsageDashboardSelectionScope: Hashable {
    let tool: TokenUsageAITool?
    let period: TokenUsageDashboardPeriod
    let periodOffset: Int
    let calendarDayID: String?
    let projectID: String?

    func differsOnlyInProject(from other: Self) -> Bool {
        tool == other.tool && period == other.period
            && periodOffset == other.periodOffset && calendarDayID == other.calendarDayID
    }
}
