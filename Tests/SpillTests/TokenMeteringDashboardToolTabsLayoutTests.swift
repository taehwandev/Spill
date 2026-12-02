import CoreGraphics
import XCTest
@testable import Spill

final class TokenMeteringDashboardToolTabsLayoutTests: XCTestCase {
    private let allWidth: CGFloat = 138
    private let spacing: CGFloat = 8
    private let minimumToolWidth: CGFloat = 196

    func testFourToolsAtMinimumWindowWidthWrapIntoBalancedTwoByTwoGrid() throws {
        // Default 1060pt window minus 320pt right rail, 34pt padding, 1pt divider.
        let totalWidth: CGFloat = 705
        let plan = ResponsiveToolTabsLayout.GridPlan.resolve(
            totalWidth: totalWidth,
            allWidth: allWidth,
            toolCount: 4,
            spacing: spacing,
            minimumToolWidth: minimumToolWidth,
            allHeight: 72
        ) { index, _ in
            // Grok Build (index 3) has no limit row, so its natural height is shorter.
            index == 3 ? 58 : 92
        }

        XCTAssertEqual(plan.columnCount, 2)
        XCTAssertEqual(plan.rowCount, 2)
        XCTAssertEqual(plan.toolFrames.count, 4)

        let allFrame = try XCTUnwrap(plan.allFrame)
        XCTAssertEqual(allFrame.minX, 0, accuracy: 0.01)
        XCTAssertEqual(allFrame.width, allWidth, accuracy: 0.01)
        XCTAssertEqual(allFrame.height, plan.totalHeight, accuracy: 0.01)
        XCTAssertEqual(plan.totalHeight, 92 + spacing + 92, accuracy: 0.01)

        // Row 2 equalizes height so Grok Build matches Antigravity's card height.
        XCTAssertEqual(plan.toolFrames[2].height, 92, accuracy: 0.01)
        XCTAssertEqual(plan.toolFrames[3].height, 92, accuracy: 0.01)

        // Every tool card stays well above the minimum readable width and inside bounds.
        for frame in plan.toolFrames {
            XCTAssertGreaterThanOrEqual(frame.width, minimumToolWidth)
            XCTAssertLessThanOrEqual(frame.maxX, totalWidth + 0.01)
        }

        assertNoOverlaps(allFrame: allFrame, toolFrames: plan.toolFrames)
    }

    func testFourToolsStayBalancedTwoByTwoAtIntermediateWidthInsteadOfThreePlusOne() throws {
        // Tool area = 800 - 138 - 8 = 654pt: fits 3 columns (604pt) but not 4 (808pt).
        let plan = ResponsiveToolTabsLayout.GridPlan.resolve(
            totalWidth: 800,
            allWidth: allWidth,
            toolCount: 4,
            spacing: spacing,
            minimumToolWidth: minimumToolWidth,
            allHeight: 72
        ) { _, _ in 92 }

        XCTAssertEqual(plan.columnCount, 2)
        XCTAssertEqual(plan.rowCount, 2)
        assertNoOverlaps(allFrame: plan.allFrame, toolFrames: plan.toolFrames)
    }

    func testFourToolsExpandToSingleRowWhenWindowIsWide() throws {
        // Tool area = 960 - 138 - 8 = 814pt >= 4 * 196 + 3 * 8 (808pt).
        let plan = ResponsiveToolTabsLayout.GridPlan.resolve(
            totalWidth: 960,
            allWidth: allWidth,
            toolCount: 4,
            spacing: spacing,
            minimumToolWidth: minimumToolWidth,
            allHeight: 72
        ) { _, _ in 92 }

        XCTAssertEqual(plan.columnCount, 4)
        XCTAssertEqual(plan.rowCount, 1)
        XCTAssertEqual(plan.totalHeight, 92, accuracy: 0.01)

        let allFrame = try XCTUnwrap(plan.allFrame)
        XCTAssertEqual(allFrame.height, 92, accuracy: 0.01)
        for frame in plan.toolFrames {
            XCTAssertEqual(frame.minY, 0, accuracy: 0.01)
            XCTAssertGreaterThanOrEqual(frame.width, minimumToolWidth)
        }
        assertNoOverlaps(allFrame: allFrame, toolFrames: plan.toolFrames)
    }

    func testFiveAndSixToolsWrapWithoutOverlap() {
        for toolCount in [1, 2, 3, 5, 6] {
            let plan = ResponsiveToolTabsLayout.GridPlan.resolve(
                totalWidth: 705,
                allWidth: allWidth,
                toolCount: toolCount,
                spacing: spacing,
                minimumToolWidth: minimumToolWidth,
                allHeight: 72
            ) { _, _ in 90 }

            XCTAssertEqual(plan.toolFrames.count, toolCount)
            assertNoOverlaps(allFrame: plan.allFrame, toolFrames: plan.toolFrames)
        }
    }

    func testInfiniteWidthProbeDoesNotTrap() {
        // SwiftUI asks for ideal size with an infinite proposal; converting
        // that width to a column count used to crash the dashboard helper.
        XCTAssertEqual(
            ResponsiveToolTabsLayout.GridPlan.balancedColumnCount(
                availableWidth: .infinity,
                toolCount: 4,
                spacing: spacing,
                minimumToolWidth: minimumToolWidth
            ),
            4
        )
        let plan = ResponsiveToolTabsLayout.GridPlan.resolve(
            totalWidth: .infinity,
            allWidth: allWidth,
            toolCount: 4,
            spacing: spacing,
            minimumToolWidth: minimumToolWidth,
            allHeight: 72
        ) { _, _ in 90 }
        XCTAssertEqual(plan.toolFrames.count, 4)
        XCTAssertTrue(plan.toolFrames.allSatisfy { $0.minX.isFinite && $0.width.isFinite })
    }

    func testFullWidthCardsStayTwoByTwoAtDefaultWindowAndSpreadWhenWide() {
        // All now sits above the grid, so cards get the whole column. The
        // dashboard's minimum card width keeps three limit columns readable.
        let minimum = TokenMeteringDashboardFilterBar.minimumToolTabWidth
        let atDefault = ResponsiveToolTabsLayout.GridPlan.resolve(
            totalWidth: 705,
            allWidth: nil,
            toolCount: 4,
            spacing: spacing,
            minimumToolWidth: minimum
        ) { _, _ in 96 }
        XCTAssertEqual(atDefault.columnCount, 2)
        XCTAssertEqual(atDefault.rowCount, 2)
        XCTAssertEqual(atDefault.toolFrames[0].minX, 0, accuracy: 0.01)
        XCTAssertEqual(atDefault.toolFrames[1].maxX, 705, accuracy: 0.01)
        assertNoOverlaps(allFrame: atDefault.allFrame, toolFrames: atDefault.toolFrames)

        let wide = ResponsiveToolTabsLayout.GridPlan.resolve(
            totalWidth: 1_200,
            allWidth: nil,
            toolCount: 4,
            spacing: spacing,
            minimumToolWidth: minimum
        ) { _, _ in 96 }
        XCTAssertEqual(wide.columnCount, 4)
        XCTAssertEqual(wide.rowCount, 1)
        for frame in wide.toolFrames {
            XCTAssertGreaterThanOrEqual(frame.width, minimum)
        }
        assertNoOverlaps(allFrame: wide.allFrame, toolFrames: wide.toolFrames)
    }

    func testZeroToolsReturnsAllFrameOnly() throws {
        let plan = ResponsiveToolTabsLayout.GridPlan.resolve(
            totalWidth: 705,
            allWidth: allWidth,
            toolCount: 0,
            spacing: spacing,
            minimumToolWidth: minimumToolWidth,
            allHeight: 72
        ) { _, _ in 90 }

        XCTAssertEqual(plan.columnCount, 0)
        XCTAssertEqual(plan.rowCount, 0)
        XCTAssertTrue(plan.toolFrames.isEmpty)
        XCTAssertEqual(try XCTUnwrap(plan.allFrame), CGRect(x: 0, y: 0, width: allWidth, height: 72))
    }

    private func assertNoOverlaps(
        allFrame: CGRect?,
        toolFrames: [CGRect],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let frames = (allFrame.map { [$0] } ?? []) + toolFrames
        for i in frames.indices {
            for j in (i + 1)..<frames.count {
                XCTAssertFalse(
                    frames[i].intersects(frames[j]),
                    "Frame \(i) (\(frames[i])) overlaps frame \(j) (\(frames[j]))",
                    file: file,
                    line: line
                )
            }
        }
    }
}
