import SwiftUI

struct TokenMeteringDashboardFilterBar: View {
    @ObservedObject var store: TokenUsageDashboardStore
    @ObservedObject var cloudServiceStatusStore: CloudServiceStatusStore
    @ObservedObject var aiStatusStore: AIStatusStore
    @Binding var isCalendarPickerPresented: Bool
    let language: TokenMeteringLanguage
    let appLanguage: SpillAppLanguage
    let selectedControlAccent: Color
    let selectedControlAccentHighlight: Color
    let limitsPresentation: TokenMeteringDashboardLimitsPresentation
    @State private var hoveredPeriodID: String? = nil
}

extension TokenMeteringDashboardFilterBar {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // All is a compact pill with the overall totals above the cards,
            // so the AI tool cards get the full width for their limit columns.
            // The cards form a balanced grid: 2x2 at the default window width,
            // one row once every card can keep its minimum width.
            if let allFilter = store.snapshot.toolFilters.first(where: { $0.tool == nil }) {
                allToolsRow(allFilter)
            }

            ResponsiveToolTabsLayout(
                spacing: 8,
                minimumToolTabWidth: Self.minimumToolTabWidth
            ) {
                ForEach(store.snapshot.toolFilters.filter { $0.tool != nil }) { filter in
                    TokenMeteringDashboardToolTab(
                        filter: filter,
                        store: store,
                        cloudServiceStatusStore: cloudServiceStatusStore,
                        aiStatusStore: aiStatusStore,
                        appLanguage: appLanguage,
                        selectedControlAccent: selectedControlAccent,
                        selectedControlAccentHighlight: selectedControlAccentHighlight,
                        limitsPresentation: limitsPresentation
                    )
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(t(.aiToolHeader))

            // The column narrows beside the rail, so the period row steps
            // down: first the period totals go, then the "period" label.
            ViewThatFits(in: .horizontal) {
                periodRow(showsLabel: true, showsTotals: true)
                periodRow(showsLabel: true, showsTotals: false)
                periodRow(showsLabel: false, showsTotals: false)
            }
        }
        .padding(.vertical, 12)
    }

    /// Wide enough for three limit columns ("Fable Weekly / 87% left /
    /// Fri 09:00"), which keeps four tools at 2x2 in the default window and
    /// lets them spread to one row only when each card keeps this width.
    static let minimumToolTabWidth: CGFloat = 280
}

extension TokenMeteringDashboardFilterBar {
    private func allToolsRow(_ filter: TokenUsageDashboardToolFilter) -> some View {
        let isSelected = store.selectedTool == nil
        let isHovered = hoveredPeriodID == Self.allToolsHoverID
        return HStack(spacing: 8) {
            Button {
                store.setSelectedTool(nil)
            } label: {
                Text(filter.title)
                    .font(.system(size: 10, weight: .bold))
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(isSelected ? selectedControlAccent : .primary)
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(
                        isSelected
                            ? selectedControlAccent.opacity(0.12)
                            : Color.primary.opacity(isHovered ? 0.06 : 0.03),
                        in: Capsule(style: .continuous)
                    )
                    .overlay {
                        Capsule(style: .continuous)
                            .stroke(
                                isSelected
                                    ? selectedControlAccent.opacity(0.26)
                                    : Color.primary.opacity(isHovered ? 0.10 : 0.05),
                                lineWidth: 0.5
                            )
                    }
                    .contentShape(Capsule(style: .continuous))
            }
            .buttonStyle(.plain)
            .animation(SpillSurfaceStyle.Hover.animation, value: isHovered)
            .onHover { hovering in
                hoveredPeriodID = hovering ? Self.allToolsHoverID : nil
            }
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            Text(filter.detail)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
    }

    private static let allToolsHoverID = "filter:tool:all"
}

extension TokenMeteringDashboardFilterBar {
    private var activeAccumulationWindowText: String {
        if let selectedCalendarDayTitle = store.snapshot.selectedCalendarDayTitle {
            return selectedCalendarDayTitle
        }

        let formatter = TokenUsageDashboardSnapshot.cachedDateFormatter(
            dateStyle: .medium,
            timeStyle: .none,
            locale: .current,
            timeZone: .current
        )

        let now = Date()
        let calendar = Calendar.current
        let offset = store.periodOffset

        switch store.selectedPeriod {
        case .today:
            let targetDate = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) ?? now
            return formatter.string(from: targetDate)
        case .sevenDays:
            let baseStart = TokenUsageDashboardSnapshot.periodStartDate(dayCount: 7, now: now, calendar: calendar)
            if let start = calendar.date(byAdding: .day, value: offset * 7, to: baseStart),
               let end = calendar.date(byAdding: .day, value: 6, to: start) {
                return "\(formatter.string(from: start)) – \(formatter.string(from: end))"
            }
            return t(.periodSevenDays)
        case .thirtyDays:
            let baseStart = TokenUsageDashboardSnapshot.periodStartDate(dayCount: 30, now: now, calendar: calendar)
            if let start = calendar.date(byAdding: .day, value: offset * 30, to: baseStart),
               let end = calendar.date(byAdding: .day, value: 29, to: start) {
                return "\(formatter.string(from: start)) – \(formatter.string(from: end))"
            }
            return t(.periodThirtyDays)
        case .all:
            if offset == 0 {
                return t(.periodAllHistory)
            } else {
                let targetYear = calendar.component(.year, from: now) + offset
                return "\(targetYear)"
            }
        }
    }

    private func periodRow(showsLabel: Bool, showsTotals: Bool) -> some View {
        HStack(spacing: 8) {
            activeWindowHeader(showsLabel: showsLabel)

            Spacer(minLength: 8)

            ForEach(store.snapshot.periodFilters) { filter in
                periodPill(filter, showsTotal: showsTotals)
            }

            TokenMeteringDashboardCalendarControl(
                store: store,
                isPresented: $isCalendarPickerPresented,
                language: language,
                selectedControlAccent: selectedControlAccent
            )
        }
    }

    private func activeWindowHeader(showsLabel: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "calendar")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.teal)
            Text(showsLabel ? "\(t(.activeWindowLabel)): \(activeAccumulationWindowText)" : activeAccumulationWindowText)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()

            if store.selectedCalendarDayID == nil {
                HStack(spacing: 4) {
                    Button {
                        store.showPreviousPeriod()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(store.snapshot.canNavigatePreviousPeriod ? Color.primary : Color.secondary.opacity(0.3))
                            .frame(width: 18, height: 18)
                            .background(Color.primary.opacity(store.snapshot.canNavigatePreviousPeriod ? 0.06 : 0.02), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(!store.snapshot.canNavigatePreviousPeriod)
                    .help("Move to previous period")

                    Button {
                        store.showNextPeriod()
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(store.snapshot.canNavigateNextPeriod ? Color.primary : Color.secondary.opacity(0.3))
                            .frame(width: 18, height: 18)
                            .background(Color.primary.opacity(store.snapshot.canNavigateNextPeriod ? 0.06 : 0.02), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(!store.snapshot.canNavigateNextPeriod)
                    .help("Move to next period")
                }
                .padding(.leading, 4)
            }
        }
        .padding(.horizontal, 4)
    }
}

extension TokenMeteringDashboardFilterBar {
    private func periodPill(_ filter: TokenUsageDashboardPeriodFilter, showsTotal: Bool) -> some View {
        let isHovered = hoveredPeriodID == filter.id
        let isSelected = store.selectedCalendarDayID == nil && store.selectedPeriod == filter.period
        return Button {
            store.setSelectedPeriod(filter.period)
        } label: {
            HStack(spacing: 6) {
                Text(filter.title)
                    .font(.system(size: 10, weight: .bold))
                    .lineLimit(1)
                // Period totals stay for at-a-glance comparison, but read as a
                // caption so the period name remains the control's label.
                if showsTotal {
                    Text(filter.detail)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(isSelected ? selectedControlAccent.opacity(0.7) : Color.secondary.opacity(0.75))
                        .lineLimit(1)
                }
            }
            .fixedSize()
            .foregroundStyle(isSelected ? selectedControlAccent : .primary)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(
                isSelected
                    ? selectedControlAccent.opacity(0.12)
                    : SpillSurfaceStyle.Surface.interactiveControlFill(isHovered: isHovered),
                in: RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.control, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.control, style: .continuous)
                    .stroke(
                        isSelected
                            ? selectedControlAccent.opacity(0.26)
                            : SpillSurfaceStyle.Border.controlStroke(isHovered: isHovered),
                        lineWidth: SpillSurfaceStyle.Border.hairlineWidth
                    )
            }
            .animation(SpillSurfaceStyle.Hover.animation, value: isHovered)
            .onHover { hovering in
                hoveredPeriodID = hovering ? filter.id : nil
            }
        }
        .buttonStyle(.plain)
    }

    private func t(_ key: TokenMeteringTextKey) -> String {
        TokenMeteringL10n.text(key, language: language)
    }
}
