import SwiftUI

/// Arranges the AI tool tabs in a balanced grid: single row when wide enough,
/// multi-row (e.g. 2x2 for 4 tools) when narrower. Every tab in a row shares
/// that row's tallest height. A tab tagged with `FixedWidthKey` is optionally
/// anchored on the leading edge at full height; the dashboard currently puts
/// `All` above the grid instead, so every tool tab gets the full width.
struct ResponsiveToolTabsLayout: Layout {
    struct FixedWidthKey: LayoutValueKey {
        static let defaultValue: CGFloat? = nil
    }

    /// Pure geometry helper kept nested under `ResponsiveToolTabsLayout` so unit
    /// tests can verify single-row, 2x2 wrap, and non-overlap invariants directly.
    struct GridPlan: Equatable {
        let allFrame: CGRect?
        let toolFrames: [CGRect]
        let columnCount: Int
        let rowCount: Int
        let totalHeight: CGFloat

        static func resolve(
            totalWidth: CGFloat,
            allWidth: CGFloat?,
            toolCount: Int,
            spacing: CGFloat,
            minimumToolWidth: CGFloat,
            allHeight: CGFloat = 0,
            measureToolHeight: (_ index: Int, _ width: CGFloat) -> CGFloat
        ) -> GridPlan {
            // SwiftUI probes ideal size with an infinite width; a non-finite
            // width would trap when the column count converts to Int.
            let clampedTotalWidth = totalWidth.isFinite ? max(0, totalWidth) : 0
            let resolvedAllWidth = allWidth.map { min($0, clampedTotalWidth) }

            guard toolCount > 0 else {
                let frame = resolvedAllWidth.map { CGRect(x: 0, y: 0, width: $0, height: allHeight) }
                return GridPlan(
                    allFrame: frame,
                    toolFrames: [],
                    columnCount: 0,
                    rowCount: 0,
                    totalHeight: frame?.height ?? 0
                )
            }

            let toolOriginX: CGFloat
            let toolAreaWidth: CGFloat
            if let resolvedAllWidth {
                toolOriginX = resolvedAllWidth + spacing
                toolAreaWidth = max(0, clampedTotalWidth - toolOriginX)
            } else {
                toolOriginX = 0
                toolAreaWidth = clampedTotalWidth
            }

            let columns = balancedColumnCount(
                availableWidth: toolAreaWidth,
                toolCount: toolCount,
                spacing: spacing,
                minimumToolWidth: minimumToolWidth
            )
            let rows = Int(ceil(Double(toolCount) / Double(columns)))
            let columnWidth = max(0, (toolAreaWidth - spacing * CGFloat(columns - 1)) / CGFloat(columns))

            var rowHeights = Array(repeating: CGFloat(0), count: rows)
            for index in 0..<toolCount {
                let row = index / columns
                let height = measureToolHeight(index, columnWidth)
                rowHeights[row] = max(rowHeights[row], height)
            }

            let gridHeight = rowHeights.reduce(0, +) + spacing * CGFloat(max(0, rows - 1))
            let totalHeight = max(allHeight, gridHeight)

            // When the anchored All card is taller than a single-row tool strip,
            // expand the single row to match so bottom edges stay aligned.
            if rows == 1 && totalHeight > gridHeight {
                rowHeights[0] = totalHeight
            }

            var toolFrames: [CGRect] = []
            toolFrames.reserveCapacity(toolCount)
            var y: CGFloat = 0
            for row in 0..<rows {
                let rowHeight = rowHeights[row]
                let rowStart = row * columns
                let rowEnd = min(toolCount, rowStart + columns)
                for index in rowStart..<rowEnd {
                    let col = index - rowStart
                    let x = toolOriginX + CGFloat(col) * (columnWidth + spacing)
                    toolFrames.append(CGRect(x: x, y: y, width: columnWidth, height: rowHeight))
                }
                y += rowHeight + spacing
            }

            let allFrame = resolvedAllWidth.map {
                CGRect(x: 0, y: 0, width: $0, height: totalHeight)
            }

            return GridPlan(
                allFrame: allFrame,
                toolFrames: toolFrames,
                columnCount: columns,
                rowCount: rows,
                totalHeight: totalHeight
            )
        }

        static func balancedColumnCount(
            availableWidth: CGFloat,
            toolCount: Int,
            spacing: CGFloat,
            minimumToolWidth: CGFloat
        ) -> Int {
            guard toolCount > 0 else { return 0 }
            guard availableWidth.isFinite else { return toolCount }
            let step = max(1, minimumToolWidth + spacing)
            let maxFitting = max(1, Int(floor((availableWidth + spacing) / step)))
            let cappedFitting = min(toolCount, maxFitting)
            let rowCount = Int(ceil(Double(toolCount) / Double(cappedFitting)))
            return max(1, Int(ceil(Double(toolCount) / Double(rowCount))))
        }
    }

    var spacing: CGFloat
    var minimumToolTabWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let fallbackWidth = subviews.reduce(CGFloat(0)) { $0 + $1.sizeThatFits(.unspecified).width }
            + spacing * CGFloat(max(0, subviews.count - 1))
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? fallbackWidth
        let plan = makePlan(totalWidth: width, subviews: subviews)
        return CGSize(width: width, height: plan.totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let partitioned = partition(subviews: subviews)
        let plan = makePlan(totalWidth: bounds.width, subviews: subviews)

        if let fixedIndex = partitioned.fixedIndex, let allFrame = plan.allFrame {
            subviews[fixedIndex].place(
                at: CGPoint(x: bounds.minX + allFrame.minX, y: bounds.minY + allFrame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: allFrame.width, height: allFrame.height)
            )
        }

        for (toolIndex, subviewIndex) in partitioned.toolIndices.enumerated() where toolIndex < plan.toolFrames.count {
            let frame = plan.toolFrames[toolIndex]
            subviews[subviewIndex].place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: frame.width, height: frame.height)
            )
        }
    }

    private func makePlan(totalWidth: CGFloat, subviews: Subviews) -> GridPlan {
        let partitioned = partition(subviews: subviews)
        let allHeight: CGFloat
        if let fixedIndex = partitioned.fixedIndex, let fixedWidth = partitioned.fixedWidth {
            allHeight = subviews[fixedIndex].sizeThatFits(ProposedViewSize(width: fixedWidth, height: nil)).height
        } else {
            allHeight = 0
        }

        return GridPlan.resolve(
            totalWidth: totalWidth,
            allWidth: partitioned.fixedWidth,
            toolCount: partitioned.toolIndices.count,
            spacing: spacing,
            minimumToolWidth: minimumToolTabWidth,
            allHeight: allHeight
        ) { toolIndex, columnWidth in
            let subview = subviews[partitioned.toolIndices[toolIndex]]
            return subview.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)).height
        }
    }

    private func partition(subviews: Subviews) -> (fixedIndex: Int?, fixedWidth: CGFloat?, toolIndices: [Int]) {
        var fixedIndex: Int?
        var fixedWidth: CGFloat?
        var toolIndices: [Int] = []
        for index in subviews.indices {
            if fixedIndex == nil, let width = subviews[index][FixedWidthKey.self] {
                fixedIndex = index
                fixedWidth = width
            } else {
                toolIndices.append(index)
            }
        }
        return (fixedIndex, fixedWidth, toolIndices)
    }
}
