/// Everything that follows the focused records: one folder, one Work Item, or all of them.
struct TokenUsageDashboardFocusedSections {
    struct Breakdown {
        let toolRows: [TokenUsageDashboardBarRow]
        let modelRows: [TokenUsageDashboardBarRow]
        let taskRows: [TokenUsageDashboardBarRow]
        let stageRows: [TokenUsageDashboardBarRow]
        let sourceRows: [TokenUsageDashboardBarRow]
    }

    let eventCount: Int
    let totalTokens: Int
    let kpis: [TokenUsageDashboardKPI]
    let inputAccounting: TokenUsageDashboardInputAccounting
    let breakdown: Breakdown
    let workflowUsage: TokenUsageDashboardWorkflowUsage
    let trendBuckets: [TokenUsageDashboardTrendBucket]
}
