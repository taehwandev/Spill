/// The lists the dashboard breakdown card can show.
enum TokenMeteringDashboardInsightsTab: String, CaseIterable, Identifiable {
    case models, tasks, stages, accounting
    var id: String { rawValue }
}
