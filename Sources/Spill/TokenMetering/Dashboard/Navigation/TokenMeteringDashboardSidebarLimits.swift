import SwiftUI

/// The limit area of one sidebar tool: up to three spelled-out readings
/// ("5-hour · 87% left · resets 14:30"), so a reader never has to open a
/// popover to learn what is left. The whole area is its own button for the
/// full detail popover, separate from the tool's select button.
struct TokenMeteringDashboardSidebarLimits: View {
    /// Nil for a tool that reports no limits at all.
    let group: TokenMeteringDashboardLimitsPresentation.ToolGroup?
    let presentation: TokenMeteringDashboardLimitsPresentation
    let tint: Color

    @State private var isPopoverPresented = false
    @State private var isHovered = false

    var body: some View {
        if let group {
            Button {
                isPopoverPresented = true
            } label: {
                readings(for: group)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        Color.primary.opacity(isHovered ? 0.07 : 0.035),
                        in: RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.badge, style: .continuous)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .help(TokenMeteringL10n.text(.limitsTitle, language: presentation.language))
            .accessibilityLabel(presentation.accessibilityText(for: group))
            .popover(isPresented: $isPopoverPresented, arrowEdge: .trailing) {
                TokenMeteringDashboardLimitDetailPopover(group: group, presentation: presentation)
            }
        } else {
            emptyLine(TokenMeteringL10n.text(.limitsNoData, language: presentation.language))
        }
    }

    @ViewBuilder
    private func readings(for group: TokenMeteringDashboardLimitsPresentation.ToolGroup) -> some View {
        if group.gauges.isEmpty {
            emptyLine(TokenMeteringL10n.text(
                TokenMeteringDashboardLimitsPresentation.emptyReason(for: group),
                language: presentation.language
            ))
        } else {
            let now = Date()
            VStack(alignment: .leading, spacing: 6) {
                ForEach(group.gauges, id: \.limitKey) { gauge in
                    reading(gauge, name: presentation.limitName(for: gauge, in: group), now: now)
                }
            }
        }
    }

    private func reading(_ gauge: TokenUsageLimitSnapshot, name: String, now: Date) -> some View {
        let severity = TokenMeteringDashboardLimitsPresentation.remainingSeverityColor(for: gauge)
        let reset = presentation.columnReset(for: gauge, now: now)
            .map { TokenMeteringL10n.limitsResetsAt($0, language: presentation.language) }

        return VStack(alignment: .leading, spacing: 3) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    valueLine(gauge, name: name, severity: severity, now: now)
                    Spacer(minLength: 5)
                    resetText(reset)
                }
                VStack(alignment: .leading, spacing: 1) {
                    valueLine(gauge, name: name, severity: severity, now: now)
                    resetText(reset)
                }
                // A name too long for one line wraps rather than widening
                // the sidebar past its column.
                VStack(alignment: .leading, spacing: 1) {
                    nameText(name)
                        .fixedSize(horizontal: false, vertical: true)
                    valueText(gauge, severity: severity, now: now)
                    resetText(reset)
                }
            }

            if let remaining = gauge.remainingPercent {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.08))
                        Capsule()
                            .fill((severity ?? tint).opacity(0.78))
                            .frame(width: max(3, geometry.size.width * CGFloat(max(0, min(1, remaining / 100)))))
                    }
                }
                .frame(height: 3)
            }
        }
        .opacity(TokenMeteringDashboardLimitsPresentation.outlivesWindow(gauge, at: now) ? 0.55 : 1)
        .help(presentation.chipTooltip(for: gauge))
    }

    private func valueLine(_ gauge: TokenUsageLimitSnapshot, name: String, severity: Color?, now: Date) -> some View {
        HStack(spacing: 4) {
            nameText(name)
            valueText(gauge, severity: severity, now: now)
        }
        .lineLimit(1)
        .fixedSize()
    }

    private func nameText(_ name: String) -> some View {
        Text(name)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
    }

    private func valueText(_ gauge: TokenUsageLimitSnapshot, severity: Color?, now: Date) -> some View {
        HStack(spacing: 4) {
            Text(presentation.columnValue(for: gauge))
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(severity ?? .primary)
            // A reading older than the stale threshold is marked in place;
            // the tooltip and accessibility text carry the exact age.
            if TokenMeteringDashboardLimitsPresentation.ageLabel(for: gauge, at: now, language: presentation.language) != nil {
                Image(systemName: "clock")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
        .lineLimit(1)
        .fixedSize()
    }

    @ViewBuilder
    private func resetText(_ reset: String?) -> some View {
        if let reset {
            Text(reset)
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
        }
    }

    private func emptyLine(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
