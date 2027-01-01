/// A selection as it reads without any Work Item focused, and the data it was read from.
/// Selecting a Work Item narrows this instead of aggregating the whole range again, and
/// clearing it shows this at once.
struct TokenUsageDashboardWorkItemBase {
    let pair: TokenUsageDashboardSnapshotPair
    let dataRevision: UInt64
}
