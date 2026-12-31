import SwiftUI

/// Daily or monthly usage trend. A single-day scope (Today or a picked
/// calendar day) has nothing to trend, so the section renders nothing there.
struct TokenMeteringDashboardTrendSection: View {
    @ObservedObject var store: TokenUsageDashboardStore
    let language: TokenMeteringLanguage
    let accent: Color
    let showsPlaceholder: Bool
    @State private var selectedTrendBucketID: String?
    @State private var hoveredBucketID: String?

    var body: some View {
        if shouldShowTrendChart {
            let buckets = store.snapshot.trendBuckets
            let selected = selectedTrendBucket(in: buckets)
            let described = buckets.first(where: { $0.id == hoveredBucketID }) ?? selected

            VStack(alignment: .leading, spacing: 8) {
                header(described)
                content(buckets: buckets, selected: selected)
            }
            .modifier(TokenMeteringDashboardCardSurface())
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var shouldShowTrendChart: Bool {
        guard store.snapshot.selectedCalendarDayID == nil else {
            return false
        }

        switch store.selectedPeriod {
        case .sevenDays, .thirtyDays, .all:
            return true
        case .today:
            return false
        }
    }

    /// The hovered bar (or else the selected one) is spelled out here.
    private func header(_ bucket: TokenUsageDashboardTrendBucket?) -> some View {
        HStack(spacing: 8) {
            Text(t(.trendTitle))
                .font(.system(size: 12.5, weight: .bold))
                .lineLimit(1)
                .help(t(.trendSubtitle) + "\n" + t(.trendHoverGuide))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if !showsPlaceholder, let bucket {
                Text(Self.headerDetail(for: bucket, language: language))
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }

    /// Trend buckets are days or months, and `detail` already spells that date
    /// out beside the total, so the axis `title` is not repeated here.
    static func headerDetail(for bucket: TokenUsageDashboardTrendBucket, language: TokenMeteringLanguage) -> String {
        "\(bucket.detail) · \(TokenMeteringL10n.localEventsDetail(eventCount: bucket.eventCount, language: language))"
    }

    @ViewBuilder
    private func content(buckets: [TokenUsageDashboardTrendBucket], selected: TokenUsageDashboardTrendBucket?) -> some View {
        if showsPlaceholder {
            TokenMeteringDashboardChartPlaceholder(
                tint: accent,
                rowCount: TokenMeteringDashboardChartPlaceholder.rowCount(fitting: 112)
            )
            .frame(height: 112, alignment: .top)
            .accessibilityHidden(true)
        } else if !buckets.contains(where: \.hasEvents) {
            TokenMeteringDashboardEmptyMessage(
                title: t(.noTrendData),
                detail: t(.waitingForEvents)
            )
        } else {
            TokenMeteringDashboardTrendChart(
                buckets: buckets,
                selectedBucketID: $selectedTrendBucketID,
                hoveredBucketID: $hoveredBucketID,
                defaultSelectedBucketID: selected?.id,
                accent: accent
            )
            if let selected {
                toolPills(selected)
            }
        }
    }

    private func toolPills(_ bucket: TokenUsageDashboardTrendBucket) -> some View {
        let rows = Array(bucket.toolRows.filter { $0.ratio > 0 }.prefix(4))
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                ForEach(rows) { toolPill($0) }
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(rows) { toolPill($0) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func toolPill(_ row: TokenUsageDashboardBarRow) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(TokenUsageAITool(rawValue: row.id.lowercased())?.dashboardTint ?? .secondary)
                .frame(width: 6, height: 6)
            Text(row.title)
                .font(.system(size: 10.5, weight: .semibold))
            Text(row.value)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    private func selectedTrendBucket(in buckets: [TokenUsageDashboardTrendBucket]) -> TokenUsageDashboardTrendBucket? {
        if let selectedTrendBucketID,
           let selectedBucket = buckets.first(where: { $0.id == selectedTrendBucketID && $0.hasEvents }) {
            return selectedBucket
        }

        return buckets.last { $0.hasEvents }
    }

    private func t(_ key: TokenMeteringTextKey) -> String {
        TokenMeteringL10n.text(key, language: language)
    }
}
