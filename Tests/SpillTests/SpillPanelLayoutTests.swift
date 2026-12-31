import AppKit
import XCTest
@testable import Spill

@MainActor
final class SpillPanelLayoutTests: XCTestCase {
    func testDefaultFrameUsesAnchorXWhenAvailable() {
        let layout = SpillPanelLayout()
        let visibleFrame = NSRect(x: 0, y: 0, width: 1_440, height: 900)
        let anchorFrame = NSRect(x: 720, y: 875, width: 26, height: 22)

        let frame = layout.defaultFrame(in: visibleFrame, screen: nil, anchorFrame: anchorFrame)

        XCTAssertEqual(frame.midX, anchorFrame.midX, accuracy: 0.001)
        XCTAssertEqual(frame.maxY, anchorFrame.minY, accuracy: 0.001)
    }

    func testDefaultFrameAttachesToMenuBarBoundaryWithoutTopGap() {
        let layout = SpillPanelLayout()
        let visibleFrame = NSRect(x: 0, y: 0, width: 1_440, height: 900)
        let anchorFrame = NSRect(x: 707, y: visibleFrame.maxY, width: 26, height: 22)

        let frame = layout.defaultFrame(
            in: visibleFrame,
            screen: nil,
            anchorFrame: anchorFrame,
            preferredSize: NSSize(width: 560, height: 480)
        )

        XCTAssertEqual(frame.midX, anchorFrame.midX, accuracy: 0.001)
        XCTAssertEqual(frame.maxY, anchorFrame.minY, accuracy: 0.001)
    }

    func testDefaultFrameClampsAnchoredPanelToRightEdge() {
        let layout = SpillPanelLayout()
        let visibleFrame = NSRect(x: 0, y: 0, width: 1_440, height: 900)
        let anchorFrame = NSRect(x: 1_428, y: 875, width: 12, height: 22)

        let frame = layout.defaultFrame(in: visibleFrame, screen: nil, anchorFrame: anchorFrame)

        XCTAssertEqual(frame.maxX, visibleFrame.maxX - SpillPanelMetrics.edgeInset, accuracy: 0.001)
        XCTAssertEqual(frame.maxY, anchorFrame.minY, accuracy: 0.001)
    }

    func testDefaultFrameIgnoresAnchorOutsideMenuBarArea() {
        let layout = SpillPanelLayout()
        let visibleFrame = NSRect(x: 0, y: 0, width: 1_440, height: 900)
        let anchorFrame = NSRect(x: 1_180, y: 180, width: 26, height: 22)

        let fallbackFrame = layout.defaultFrame(in: visibleFrame, screen: nil)
        let frame = layout.defaultFrame(in: visibleFrame, screen: nil, anchorFrame: anchorFrame)

        XCTAssertEqual(frame.minX, fallbackFrame.minX, accuracy: 0.001)
        XCTAssertEqual(frame.minY, fallbackFrame.minY, accuracy: 0.001)
        XCTAssertEqual(frame.width, fallbackFrame.width, accuracy: 0.001)
        XCTAssertEqual(frame.height, fallbackFrame.height, accuracy: 0.001)
    }

    func testDefaultFrameClampsHeightToVisibleFrame() {
        let layout = SpillPanelLayout()
        let visibleFrame = NSRect(x: 0, y: 0, width: 900, height: 560)

        let frame = layout.defaultFrame(in: visibleFrame, screen: nil)

        XCTAssertEqual(frame.height, visibleFrame.height - SpillPanelMetrics.edgeInset * 2, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(frame.minY, visibleFrame.minY + SpillPanelMetrics.edgeInset - 0.001)
        XCTAssertLessThanOrEqual(frame.maxY, visibleFrame.maxY - SpillPanelMetrics.edgeInset + 0.001)
    }

    func testDefaultFrameUsesPreferredContentSize() {
        let layout = SpillPanelLayout()
        let visibleFrame = NSRect(x: 0, y: 0, width: 1_440, height: 900)
        let preferredSize = NSSize(width: 560, height: 480)

        let frame = layout.defaultFrame(in: visibleFrame, screen: nil, preferredSize: preferredSize)

        XCTAssertEqual(frame.width, preferredSize.width, accuracy: 0.001)
        XCTAssertEqual(frame.height, preferredSize.height, accuracy: 0.001)
    }

    func testContentSizerExpandsForAdditionalRows() {
        let visibleFrame = NSRect(x: 0, y: 0, width: 1_440, height: 900)
        let compactSize = SpillPanelContentSizer.preferredSize(
            statusModuleCount: 0,
            windowActionCount: 6,
            visibleFrame: visibleFrame
        )
        let expandedSize = SpillPanelContentSizer.preferredSize(
            statusModuleCount: 3,
            showsTokenMetering: true,
            windowActionCount: 10,
            visibleFrame: visibleFrame
        )

        XCTAssertGreaterThan(expandedSize.height, compactSize.height)
        XCTAssertLessThanOrEqual(expandedSize.height, visibleFrame.height - SpillPanelMetrics.edgeInset * 2)
    }

    func testContentSizerDoesNotReserveHeightForEmptyAISection() {
        let visibleFrame = NSRect(x: 0, y: 0, width: 1_440, height: 900)
        let sizeWithoutAI = SpillPanelContentSizer.preferredSize(
            statusModuleCount: 0,
            windowActionCount: 6,
            visibleFrame: visibleFrame
        )
        let sizeWithAI = SpillPanelContentSizer.preferredSize(
            statusModuleCount: 0,
            showsTokenMetering: true,
            windowActionCount: 6,
            visibleFrame: visibleFrame
        )

        XCTAssertGreaterThan(sizeWithAI.height, sizeWithoutAI.height)
    }

    func testContentSizerExpandsForUpdateBannerOnlyWhenVisible() {
        let visibleFrame = NSRect(x: 0, y: 0, width: 1_440, height: 900)
        let sizeWithoutUpdate = SpillPanelContentSizer.preferredSize(
            statusModuleCount: 2,
            windowActionCount: 6,
            visibleFrame: visibleFrame
        )
        let sizeWithUpdate = SpillPanelContentSizer.preferredSize(
            statusModuleCount: 2,
            windowActionCount: 6,
            visibleFrame: visibleFrame,
            showsUpdateBanner: true
        )

        XCTAssertGreaterThan(sizeWithUpdate.height, sizeWithoutUpdate.height)
        XCTAssertLessThanOrEqual(sizeWithUpdate.height, visibleFrame.height - SpillPanelMetrics.edgeInset * 2)
    }

    func testContentSizerFitsDefaultFiveModuleConfigurationWithoutScrolling() {
        let visibleFrame = NSRect(x: 0, y: 0, width: 1_440, height: 900)
        let defaultConfigSize = SpillPanelContentSizer.preferredSize(
            statusModuleCount: 5,
            showsTokenMetering: true,
            windowActionCount: 13,
            visibleFrame: visibleFrame
        )

        XCTAssertLessThanOrEqual(defaultConfigSize.height, SpillPanelMetrics.defaultHeight)
    }

    func testResolvedSectionSpacingIsStrictlyIncreasingAcrossFullSettingRange() {
        var previous: CGFloat = -1
        for rawSpacing in 6...24 {
            let resolved = SpillPanelContentSizer.resolvedSectionSpacing(for: Double(rawSpacing))
            XCTAssertGreaterThan(
                resolved,
                previous,
                "panelSectionSpacing=\(rawSpacing) should produce strictly larger spacing than \(rawSpacing - 1)"
            )
            previous = resolved
        }

        XCTAssertEqual(
            SpillPanelContentSizer.resolvedSectionSpacing(for: SpillPanelContentSizer.defaultSectionSpacing),
            8,
            accuracy: 0.001
        )
    }

    func testContentSizerReflectsSectionSpacingAcrossFullSettingRange() {
        let visibleFrame = NSRect(x: 0, y: 0, width: 1_440, height: 900)
        let compactSize = SpillPanelContentSizer.preferredSize(
            statusModuleCount: 5,
            showsTokenMetering: true,
            windowActionCount: 13,
            visibleFrame: visibleFrame,
            sectionSpacing: 6
        )
        let defaultSize = SpillPanelContentSizer.preferredSize(
            statusModuleCount: 5,
            showsTokenMetering: true,
            windowActionCount: 13,
            visibleFrame: visibleFrame,
            sectionSpacing: SpillPanelContentSizer.defaultSectionSpacing
        )
        let spaciousSize = SpillPanelContentSizer.preferredSize(
            statusModuleCount: 5,
            showsTokenMetering: true,
            windowActionCount: 13,
            visibleFrame: visibleFrame,
            sectionSpacing: 24
        )

        XCTAssertLessThan(compactSize.height, defaultSize.height)
        XCTAssertLessThanOrEqual(defaultSize.height, SpillPanelMetrics.defaultHeight)
        XCTAssertGreaterThan(spaciousSize.height, defaultSize.height)
        let expectedDelta = (
            SpillPanelContentSizer.resolvedSectionSpacing(for: 24)
                - SpillPanelContentSizer.resolvedSectionSpacing(for: 6)
        ) * 3
        XCTAssertEqual(spaciousSize.height - compactSize.height, expectedDelta, accuracy: 1.0)
    }
}
