import SwiftUI

/// Pinned period row: the dated window with previous/next, the period choices
/// with their totals, and the date picker. It steps down as the column
/// narrows: totals go first, then the "period" label, then it takes two rows.
struct TokenMeteringDashboardPeriodBar: View {
    @ObservedObject var store: TokenUsageDashboardStore
    @Binding var isCalendarPickerPresented: Bool
    let language: TokenMeteringLanguage
    let selectedControlAccent: Color
    @State private var hoveredPeriodID: String?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            row(showsLabel: true, showsTotals: true)
            row(showsLabel: true, showsTotals: false)
            row(showsLabel: false, showsTotals: false)
            VStack(alignment: .leading, spacing: 6) {
                activeWindowControl(showsLabel: false)
                periodControls(showsTotals: false)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func row(showsLabel: Bool, showsTotals: Bool) -> some View {
        HStack(spacing: 8) {
            activeWindowControl(showsLabel: showsLabel)
            Spacer(minLength: 8)
            periodControls(showsTotals: showsTotals)
        }
    }

    private func periodControls(showsTotals: Bool) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 3) {
                ForEach(store.snapshot.periodFilters) { filter in
                    periodButton(filter, showsTotal: showsTotals)
                }
            }
            .padding(2)
            .background(
                Color.primary.opacity(0.035),
                in: RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.control + 2, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.control + 2, style: .continuous)
                    .stroke(SpillSurfaceStyle.Border.controlStroke(), lineWidth: SpillSurfaceStyle.Border.hairlineWidth)
            }

            TokenMeteringDashboardCalendarControl(
                store: store,
                isPresented: $isCalendarPickerPresented,
                language: language,
                selectedControlAccent: selectedControlAccent
            )
        }
    }

    private func activeWindowControl(showsLabel: Bool) -> some View {
        let window = TokenMeteringDashboardHeadline.windowText(
            period: store.selectedPeriod,
            offset: store.periodOffset,
            selectedDayTitle: store.snapshot.selectedCalendarDayTitle,
            language: language
        )
        return HStack(spacing: 6) {
            Image(systemName: "calendar")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(showsLabel ? "\(t(.activeWindowLabel)): \(window)" : window)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.88))
                .lineLimit(1)
                .fixedSize()

            if store.selectedCalendarDayID == nil {
                HStack(spacing: 3) {
                    navButton("chevron.left", label: t(.previousPeriod), enabled: store.snapshot.canNavigatePreviousPeriod) {
                        store.showPreviousPeriod()
                    }
                    navButton("chevron.right", label: t(.nextPeriod), enabled: store.snapshot.canNavigateNextPeriod) {
                        store.showNextPeriod()
                    }
                }
                .padding(.leading, 2)
            }
        }
    }

    private func navButton(
        _ systemImage: String,
        label: String,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(enabled ? Color.primary : Color.secondary.opacity(0.32))
                .frame(width: 24, height: 24)
                .background(
                    Color.primary.opacity(enabled ? 0.06 : 0.02),
                    in: RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.badge, style: .continuous)
                )
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(label)
        .accessibilityLabel(label)
    }

    private func periodButton(_ filter: TokenUsageDashboardPeriodFilter, showsTotal: Bool) -> some View {
        let isHovered = hoveredPeriodID == filter.id
        let isSelected = store.selectedCalendarDayID == nil && store.selectedPeriod == filter.period
        return Button {
            store.setSelectedPeriod(filter.period)
        } label: {
            HStack(spacing: 5) {
                Text(filter.title)
                    .font(.system(size: 10.5, weight: isSelected ? .bold : .medium))
                if showsTotal {
                    Text(filter.detail)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(isSelected ? Color.primary.opacity(0.75) : Color.secondary)
                }
            }
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(isSelected ? .primary : .secondary)
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(
                Color.primary.opacity(isSelected ? 0.10 : (isHovered ? 0.045 : 0)),
                in: RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.badge, style: .continuous)
            )
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.badge, style: .continuous)
                        .stroke(Color.primary.opacity(0.16), lineWidth: SpillSurfaceStyle.Border.hairlineWidth)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(SpillSurfaceStyle.Hover.animation, value: isHovered)
        .onHover { hoveredPeriodID = $0 ? filter.id : nil }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func t(_ key: TokenMeteringTextKey) -> String {
        TokenMeteringL10n.text(key, language: language)
    }
}
