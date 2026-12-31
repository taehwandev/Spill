import SwiftUI

/// Proportional input/output split with its two legends.
struct TokenMeteringDashboardIOBar: View {
    let inputKPI: TokenUsageDashboardKPI?
    let outputKPI: TokenUsageDashboardKPI?
    let inputRatio: Double
    let outputRatio: Double
    let accent: Color
    let marker: TokenUsageLiveUpdateMarker
    let isLiveUpdated: (String) -> Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geometry in
                let totalWidth = max(1, geometry.size.width)
                let input = max(0, min(1, inputRatio))
                let output = max(0, min(1 - input, outputRatio))
                HStack(spacing: 2) {
                    if input > 0 {
                        segment(Color.primary.opacity(0.42))
                            .frame(width: max(4, totalWidth * CGFloat(input) - 1))
                    }
                    if output > 0 {
                        segment(accent.opacity(0.82))
                            .frame(width: max(4, totalWidth * CGFloat(output) - 1))
                    }
                    if input == 0 && output == 0 {
                        segment(Color.primary.opacity(0.06))
                    }
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    legends
                }
                VStack(alignment: .leading, spacing: 4) {
                    legends
                }
            }
        }
    }

    private func segment(_ color: Color) -> some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous).fill(color)
    }

    @ViewBuilder
    private var legends: some View {
        if let inputKPI {
            legend(inputKPI, dot: Color.primary.opacity(0.55))
        }
        if let outputKPI {
            legend(outputKPI, dot: accent.opacity(0.85))
        }
    }

    private func legend(_ kpi: TokenUsageDashboardKPI, dot: Color) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(dot)
                .frame(width: 6, height: 6)
            Text(kpi.title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(kpi.value)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .contentTransition(.numericText())
                .animation(.snappy(duration: 0.35), value: kpi.value)
            Text(kpi.detail)
                .font(.system(size: 10, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            TokenMeteringLiveUpdateDot(isActive: isLiveUpdated("kpi:\(kpi.id)"), marker: marker)
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}
