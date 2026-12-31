import SwiftUI

/// Ranked rows. The leading rows answer "what dominated"; the long tail stays
/// one click away. A tool-split row is taller, so fewer of them fill the same
/// height and neighboring breakdown cards stay close in length. A row mixing several tools splits its bar
/// by tool; otherwise the bar stays neutral.
struct TokenMeteringDashboardDistributionRows: View {
    static let collapsedRowLimit = 8
    static let collapsedSplitRowLimit = 5

    let rows: [TokenUsageDashboardBarRow]
    let emptyTitle: String
    let idPrefix: String
    let language: TokenMeteringLanguage
    let marker: TokenUsageLiveUpdateMarker
    let isLiveUpdated: (String) -> Bool
    @State private var hoveredRowID: String?
    @State private var showsAllRows = false

    var body: some View {
        let allRows = rows.filter { $0.ratio > 0 }
        if allRows.isEmpty {
            TokenMeteringDashboardEmptyMessage(title: emptyTitle, detail: t(.waitingForEvents))
        } else {
            // Split by tool only when the list actually mixes tools.
            let showsToolSplit = Set(allRows.flatMap { $0.toolShares.map(\.tool) }).count > 1
            let limit = showsToolSplit ? Self.collapsedSplitRowLimit : Self.collapsedRowLimit
            let visibleRows = showsAllRows ? allRows : Array(allRows.prefix(limit))

            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(visibleRows.enumerated()), id: \.element.id) { index, row in
                    rowView(row, isLeader: index == 0, showsToolSplit: showsToolSplit)
                }
                if allRows.count > limit {
                    showAllRowsToggle(totalCount: allRows.count)
                }
            }
        }
    }

    private func rowView(_ row: TokenUsageDashboardBarRow, isLeader: Bool, showsToolSplit: Bool) -> some View {
        let liveUpdateID = "\(idPrefix):\(row.id)"
        let isRowLiveUpdated = isLiveUpdated(liveUpdateID)
        let isHovered = hoveredRowID == liveUpdateID
        let splits = showsToolSplit && !row.toolShares.isEmpty

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                TokenMeteringLiveUpdateDot(isActive: isRowLiveUpdated, marker: marker)
                Text(row.title)
                    .font(.system(size: 10.5, weight: isLeader ? .bold : .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(row.title)
                Spacer(minLength: 6)
                Text(row.value)
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
                    .contentTransition(.numericText())
            }

            bar(row, isLeader: isLeader, splits: splits)

            if splits {
                toolShareCaption(row.toolShares)
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.badge, style: .continuous)
                .fill(Color.primary.opacity(isHovered ? 0.04 : 0))
        )
        .onHover { hoveredRowID = $0 ? liveUpdateID : nil }
        .modifier(TokenMeteringLiveUpdateEffect(
            isActive: isRowLiveUpdated && !isHovered,
            marker: marker,
            cornerRadius: SpillSurfaceStyle.Radius.badge
        ))
        .accessibilityElement(children: .combine)
    }

    private func bar(_ row: TokenUsageDashboardBarRow, isLeader: Bool, splits: Bool) -> some View {
        GeometryReader { geometry in
            let barWidth = max(CGFloat(4), geometry.size.width * CGFloat(max(0, min(1, row.ratio))))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.055))
                if splits {
                    HStack(spacing: 0) {
                        ForEach(row.toolShares) { share in
                            Rectangle()
                                .fill(share.tool.dashboardTint.opacity(0.85))
                                .frame(width: barWidth * CGFloat(share.ratio))
                        }
                    }
                    .frame(width: barWidth, alignment: .leading)
                    .clipShape(Capsule())
                } else {
                    Capsule()
                        .fill(Color.primary.opacity(isLeader ? 0.42 : 0.24))
                        .frame(width: barWidth)
                }
            }
        }
        .frame(height: 4)
    }

    private func toolShareCaption(_ shares: [TokenUsageDashboardToolShare]) -> some View {
        ViewThatFits(in: .horizontal) {
            shareEntries(shares, showsName: true)
            shareEntries(shares, showsName: false)
        }
    }

    private func shareEntries(_ shares: [TokenUsageDashboardToolShare], showsName: Bool) -> some View {
        HStack(spacing: 8) {
            ForEach(shares) { share in
                HStack(spacing: 3) {
                    Circle()
                        .fill(share.tool.dashboardTint)
                        .frame(width: 5, height: 5)
                    if showsName {
                        Text(share.tool.compactDashboardLabel(language: language))
                    }
                    Text(TokenUsageDashboardSnapshot.formatPercentage(share.ratio * 100.0))
                        .monospacedDigit()
                }
                .help("\(share.tool.dashboardLabel(language: language)) \(TokenUsageDashboardSnapshot.formatTokens(share.tokens))")
            }
        }
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .fixedSize()
    }

    private func showAllRowsToggle(totalCount: Int) -> some View {
        Button {
            showsAllRows.toggle()
        } label: {
            HStack(spacing: 4) {
                Text(showsAllRows ? t(.showFewerRows) : TokenMeteringL10n.showAllRows(count: totalCount, language: language))
                    .font(.system(size: 10, weight: .semibold))
                Image(systemName: showsAllRows ? "chevron.up" : "chevron.down")
                    .font(.system(size: 10, weight: .bold))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
            .frame(minHeight: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func t(_ key: TokenMeteringTextKey) -> String {
        TokenMeteringL10n.text(key, language: language)
    }
}
