import SwiftUI

/// The limit area inside one AI tool card: up to three spelled-out columns
/// ("5-hour / 87% left / 14:30"), so a reader never has to decode "5h", guess
/// whether a percent is used or left, or open a popover to learn the reset.
/// The whole area stays its own button for the full detail popover, separate
/// from the card's select button, so opening detail never changes the filter.
struct TokenMeteringDashboardToolTabLimits: View {
    /// Nil for a tool that reports no limits at all; the area still renders
    /// so cards in one row keep the same shape.
    let group: TokenMeteringDashboardLimitsPresentation.ToolGroup?
    let presentation: TokenMeteringDashboardLimitsPresentation

    @State private var isPopoverPresented = false
    @State private var isHovered = false

    var body: some View {
        if let group {
            Button {
                isPopoverPresented = true
            } label: {
                columns(for: group)
                    .overlay(alignment: .topTrailing) {
                        // The detail cue appears on hover so it never takes a
                        // column's width; the whole area is the hit target.
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.tertiary)
                            .opacity(isHovered ? 1 : 0)
                            .padding(.top, 2)
                            .accessibilityHidden(true)
                    }
                    .modifier(LimitAreaBackground(isHovered: isHovered))
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .help(TokenMeteringL10n.text(.limitsTitle, language: presentation.language))
            .accessibilityLabel(presentation.accessibilityText(for: group))
            .popover(isPresented: $isPopoverPresented) {
                popoverContent(for: group)
            }
        } else {
            emptyLine(TokenMeteringL10n.text(.limitsNoData, language: presentation.language))
                .modifier(LimitAreaBackground(isHovered: false))
        }
    }

    @ViewBuilder
    private func columns(for group: TokenMeteringDashboardLimitsPresentation.ToolGroup) -> some View {
        if group.gauges.isEmpty {
            emptyLine(TokenMeteringL10n.text(
                TokenMeteringDashboardLimitsPresentation.emptyReason(for: group),
                language: presentation.language
            ))
        } else {
            let now = Date()
            HStack(alignment: .top, spacing: 10) {
                ForEach(group.gauges, id: \.limitKey) { gauge in
                    column(gauge, now: now)
                }
                // Keep one or two columns at the same width they have in a
                // three-column card, so values line up across cards.
                ForEach(group.gauges.count..<TokenMeteringDashboardLimitsPresentation.slotCount, id: \.self) { _ in
                    Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                }
            }
        }
    }

    private func column(_ gauge: TokenUsageLimitSnapshot, now: Date) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(presentation.columnTitle(for: gauge))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)

            HStack(spacing: 3) {
                Text(presentation.columnValue(for: gauge))
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(
                        TokenMeteringDashboardLimitsPresentation.remainingSeverityColor(for: gauge) ?? .primary
                    )
                // A reading older than the stale threshold is marked in place;
                // the tooltip and accessibility text carry the exact age.
                if TokenMeteringDashboardLimitsPresentation.ageLabel(for: gauge, at: now, language: presentation.language) != nil {
                    Image(systemName: "clock")
                        .font(.system(size: 8, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }

            // Reserve the reset line even when a limit has none, so values in
            // neighboring columns and cards stay on one baseline.
            Text(presentation.columnReset(for: gauge, now: now)
                .map { TokenMeteringL10n.limitsResetsAt($0, language: presentation.language) } ?? " ")
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.tertiary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(TokenMeteringDashboardLimitsPresentation.outlivesWindow(gauge, at: now) ? 0.55 : 1)
        .help(presentation.chipTooltip(for: gauge))
    }

    private func emptyLine(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func popoverContent(for group: TokenMeteringDashboardLimitsPresentation.ToolGroup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(group.tool.dashboardLabel(language: presentation.language))
                .font(.system(size: 12, weight: .semibold))

            if group.snapshots.isEmpty {
                Text(TokenMeteringL10n.text(.limitsNoReading, language: presentation.language))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            ForEach(group.snapshots, id: \.limitKey) { snapshot in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        TokenUsageLimitRing(snapshot: snapshot, diameter: 12)
                        Text(presentation.detailTitle(for: snapshot))
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                    }
                    if let resetsAt = snapshot.resetsAt {
                        Text(TokenMeteringL10n.limitsResetsAt(
                            presentation.resetStamp(for: resetsAt),
                            language: presentation.language
                        ))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .padding(.leading, 20)
                    }
                }
                .help(presentation.chipTooltip(for: snapshot))
            }
        }
        .padding(12)
        .frame(minWidth: 180, alignment: .leading)
    }
}

/// The shared inset panel behind the limit area, with or without readings.
private struct LimitAreaBackground: ViewModifier {
    let isHovered: Bool

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(
                Color.primary.opacity(isHovered ? 0.07 : 0.035),
                in: RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.badge, style: .continuous)
            )
            .contentShape(RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.badge, style: .continuous))
            .animation(SpillSurfaceStyle.Hover.animation, value: isHovered)
    }
}
