/// The folder, and for a Work Item also the task and stage, a dashboard view is narrowed to.
struct TokenUsageDashboardDrilldown: Equatable {
    var projectID: String?
    var taskType: String?
    var stage: String?

    static let none = TokenUsageDashboardDrilldown()

    var conditions: [(sql: String, value: String)] {
        [("project_id = ?", projectID), ("task_type = ?", taskType), ("stage = ?", stage)]
            .compactMap { sql, value in value.map { (sql, $0) } }
    }
}

extension DashboardGroupedAggregate {
    func narrowed(to drilldown: TokenUsageDashboardDrilldown) -> DashboardGroupedAggregate {
        guard drilldown != .none else { return self }
        return DashboardGroupedAggregate(rows: rows.filter { row in
            (drilldown.projectID.map { row.projectID == $0 } ?? true)
                && (drilldown.taskType.map { row.taskType == $0 } ?? true)
                && (drilldown.stage.map { row.stage == $0 } ?? true)
        })
    }
}
