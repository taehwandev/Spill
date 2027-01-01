import SwiftUI

/// Headline usage: what the number covers, the total with its change against
/// the previous period, the most used model, label coverage, and the
/// input/output split.
struct TokenMeteringDashboardHeroSection: View {
    @ObservedObject var store: TokenUsageDashboardStore
    let language: TokenMeteringLanguage
    let accent: Color
    let showsPlaceholder: Bool

    var body: some View {
        let kpis = store.snapshot.usageKPIs(for: store.snapshotInputScope, language: language)
        let total = kpis.first(where: { $0.id == "total" })
        let rawInput = store.snapshot.inputAccounting.rawInputTokens
        let allTokens = Double(max(1, store.snapshot.totalTokens))

        VStack(alignment: .leading, spacing: 7) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: 16) {
                    totalBlock(total).fixedSize()
                    Spacer(minLength: 10)
                    quietColumns(alignment: .trailing)
                }
                VStack(alignment: .leading, spacing: 8) {
                    totalBlock(total)
                    quietColumns(alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            TokenMeteringDashboardIOBar(
                inputKPI: kpis.first(where: { $0.id == "input" }),
                outputKPI: kpis.first(where: { $0.id == "output" }),
                inputRatio: showsPlaceholder ? 0 : Double(rawInput) / allTokens,
                outputRatio: showsPlaceholder ? 0 : Double(max(0, store.snapshot.totalTokens - rawInput)) / allTokens,
                accent: accent,
                marker: store.liveUpdateMarker,
                isLiveUpdated: { store.isLiveUpdated($0) }
            )
        }
        .redacted(reason: showsPlaceholder ? .placeholder : [])
    }

    private var headline: String {
        let folderTitle = store.selectedProjectID.flatMap { projectID in
            store.snapshot.projectFilters.first(where: { $0.projectID == projectID })?.title
        }
        return TokenMeteringDashboardHeadline.title(
            sessionTitle: store.isAwaitingSelection ? nil : store.snapshot.selectedSession?.title,
            tool: store.selectedTool,
            folderTitle: folderTitle,
            periodText: TokenMeteringDashboardHeadline.periodText(
                period: store.selectedPeriod,
                offset: store.periodOffset,
                selectedDayTitle: store.selectedCalendarDayTitle,
                language: language
            ),
            language: language
        )
    }

    private func totalBlock(_ total: TokenUsageDashboardKPI?) -> some View {
        let comparison = store.snapshot.usageComparison(for: store.snapshotInputScope)
        let isLiveUpdated = store.isLiveUpdated("kpi:total")

        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(headline)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(headline)
                    .accessibilityAddTraits(.isHeader)
                if store.isAwaitingSelection {
                    selectionStatus
                }
                if let comparison, !showsPlaceholder {
                    TokenMeteringDashboardDeltaBadge(comparison: comparison)
                }
            }
            // The title already names the new selection; only its numbers wait.
            .unredacted()

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(total?.value ?? "0")
                    .font(.system(size: 32, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(accent)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.35), value: total?.value)
                TokenMeteringLiveUpdateDot(isActive: isLiveUpdated, marker: store.liveUpdateMarker, tint: accent)

                Text(total?.detail ?? "")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                if let previous = store.snapshot.comparisonTotalTokens, !comparisonPeriodLabel.isEmpty, !showsPlaceholder {
                    Text("· \(comparisonPeriodLabel): \(TokenUsageDashboardSnapshot.formatTokens(previous))")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    @ViewBuilder
    private var selectionStatus: some View {
        if store.didFailToLoadSelection {
            statusText(.selectionLoadFailed)
        } else {
            HStack(spacing: 4) {
                ProgressView().controlSize(.mini)
                statusText(.selectionLoading)
            }
        }
    }

    private func statusText(_ key: TokenMeteringTextKey) -> some View {
        Text(t(key))
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize()
    }

    /// Hidden while a Work Item is selected: its detail column lists both.
    @ViewBuilder
    private func quietColumns(alignment: HorizontalAlignment) -> some View {
        if store.snapshot.selectedSession == nil {
            HStack(spacing: 14) {
                if let topModel = store.snapshot.modelRows.first {
                    quietColumn(title: t(.topModel), value: topModel.title, detail: topModel.value, alignment: alignment)
                }
                if let coverage = store.snapshot.workflowUsage.rows.first {
                    Divider().frame(height: 28)
                    quietColumn(title: t(.labelCoverageShort), value: coverage.value, detail: coverage.title, alignment: alignment)
                }
            }
        }
    }

    private func quietColumn(
        title: String,
        value: String,
        detail: String,
        alignment: HorizontalAlignment
    ) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .truncationMode(.middle)
                .frame(maxWidth: 200, alignment: Alignment(horizontal: alignment, vertical: .center))
                .help(value)
            Text(detail)
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .combine)
    }

    private var comparisonPeriodLabel: String {
        switch store.selectedPeriod {
        case .today: return t(.relativeYesterday)
        case .sevenDays: return t(.relativePreviousWeek)
        case .thirtyDays: return t(.relativePreviousMonth)
        case .all: return ""
        }
    }

    private func t(_ key: TokenMeteringTextKey) -> String {
        TokenMeteringL10n.text(key, language: language)
    }
}
