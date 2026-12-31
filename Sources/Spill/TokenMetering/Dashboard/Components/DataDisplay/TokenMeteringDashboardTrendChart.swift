import SwiftUI

/// Usage bars per day or month. Each bar is a button, so it can be reached by
/// keyboard and VoiceOver; hovering describes it in the section header.
struct TokenMeteringDashboardTrendChart: View {
    let buckets: [TokenUsageDashboardTrendBucket]
    @Binding var selectedBucketID: String?
    @Binding var hoveredBucketID: String?
    let defaultSelectedBucketID: String?
    let accent: Color
    var height: CGFloat = 112

    /// Room one date label needs before it would collide with its neighbor.
    static let labelSlotWidth: CGFloat = 36

    var body: some View {
        GeometryReader { geometry in
            let chartHeight = max(CGFloat(1), geometry.size.height - 20)
            let spacing: CGFloat = buckets.count > 15 ? 3 : 7
            let slot = (geometry.size.width + spacing) / CGFloat(max(1, buckets.count))
            let labeled = Self.labeledIndices(
                count: buckets.count,
                slotWidth: slot,
                highlighted: buckets.firstIndex { isHighlighted($0) }
            )

            ZStack(alignment: .bottom) {
                gridLines(width: geometry.size.width, chartHeight: chartHeight)

                HStack(alignment: .bottom, spacing: spacing) {
                    ForEach(Array(buckets.enumerated()), id: \.element.id) { index, bucket in
                        bar(bucket, chartHeight: chartHeight, showsLabel: labeled.contains(index))
                    }
                }
            }
        }
        .frame(height: height)
    }

    /// Every Nth bucket, counted back from the newest, keeps a date label. The
    /// highlighted bar always keeps its own, and clears its neighbors.
    static func labeledIndices(count: Int, slotWidth: CGFloat, highlighted: Int?) -> Set<Int> {
        guard count > 0 else { return [] }
        let step = max(1, Int((labelSlotWidth / max(1, slotWidth)).rounded(.up)))
        var indices = Set(stride(from: count - 1, through: 0, by: -step))
        if let highlighted {
            indices = indices.filter { abs($0 - highlighted) >= step }
            indices.insert(highlighted)
        }
        return indices
    }

    private func isHighlighted(_ bucket: TokenUsageDashboardTrendBucket) -> Bool {
        hoveredBucketID == bucket.id
            || selectedBucketID == bucket.id
            || (selectedBucketID == nil && defaultSelectedBucketID == bucket.id)
    }

    private func gridLines(width: CGFloat, chartHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            ForEach(0..<3, id: \.self) { _ in
                Path { path in
                    path.move(to: .zero)
                    path.addLine(to: CGPoint(x: width, y: 0))
                }
                .stroke(style: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                .foregroundStyle(Color.primary.opacity(0.045))
                .frame(height: 1)
                Spacer(minLength: 0)
            }
        }
        .frame(height: chartHeight)
        .padding(.bottom, 20)
    }

    private func bar(_ bucket: TokenUsageDashboardTrendBucket, chartHeight: CGFloat, showsLabel: Bool) -> some View {
        let highlighted = isHighlighted(bucket)

        return Button {
            if bucket.hasEvents {
                selectedBucketID = bucket.id
            }
        } label: {
            VStack(spacing: 5) {
                Spacer(minLength: 0)

                ZStack(alignment: .bottom) {
                    // The empty track stays barely there so usage carries the weight.
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.primary.opacity(bucket.hasEvents ? 0.014 : 0.008))
                        .frame(height: chartHeight)

                    if bucket.hasEvents {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: highlighted
                                        ? [accent, accent.opacity(0.76)]
                                        : [Color.primary.opacity(0.28), Color.primary.opacity(0.14)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(height: max(CGFloat(5), chartHeight * CGFloat(bucket.ratio)))
                    }
                }
                .frame(height: chartHeight)

                label(bucket, highlighted: highlighted, isShown: showsLabel)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hoveredBucketID = $0 ? bucket.id : nil }
        .accessibilityLabel("\(bucket.title), \(bucket.detail)")
        .accessibilityAddTraits(selectedBucketID == bucket.id ? .isSelected : [])
    }

    /// Drawn over a fixed-height slot so a wide label never widens its bar.
    private func label(_ bucket: TokenUsageDashboardTrendBucket, highlighted: Bool, isShown: Bool) -> some View {
        Color.clear
            .frame(height: 13)
            .overlay {
                if isShown {
                    Text(bucket.title)
                        .font(.system(size: 10, weight: highlighted ? .bold : .medium, design: .monospaced))
                        .foregroundStyle(highlighted ? Color.primary : (bucket.hasEvents ? Color.secondary : Color.secondary.opacity(0.6)))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
    }
}
