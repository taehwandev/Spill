import AppKit
import XCTest
@testable import Spill

/// Every frame of the animated trigger icon makes AppKit re-render the whole status item, so the
/// text and chart views must hand their layer the same bitmap until what they show changes.
@MainActor
final class MenuBarRedrawConditionTests: XCTestCase {
    private final class ScaledWindow: NSWindow {
        var scale: CGFloat = 2
        override var backingScaleFactor: CGFloat { scale }
    }

    override func setUp() async throws {
        let original = MenuBarLayerContents.screenScales
        MenuBarLayerContents.screenScales = { [2] }
        addTeardownBlock { @MainActor in MenuBarLayerContents.screenScales = original }
    }

    /// A 2x bitmap would be downsampled on a 1x display, so those setups keep drawing per scale.
    func testDisplaysBelowRetinaKeepDrawingForEachDestinationScale() {
        let views: [NSView] = [makeTextView().view, makeSparkline().view]
        XCTAssertTrue(views.allSatisfy(\.wantsUpdateLayer))

        MenuBarLayerContents.screenScales = { [2, 1] }

        XCTAssertFalse(views.contains(where: \.wantsUpdateLayer))
    }

    func testTextKeepsOneImageWhileNothingChanges() throws {
        let (view, _) = makeTextView()
        let first = try image(of: view, .aqua)

        view.stringValue = "5%"
        view.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        view.textColor = .labelColor
        view.alignment = .left
        view.needsDisplay = true

        XCTAssertTrue(try image(of: view, .aqua) === first)
    }

    func testTextRedrawsWhenValueOrLookChanges() throws {
        let (view, _) = makeTextView()
        var previous = try image(of: view, .aqua)
        let changes: [(String, () -> Void)] = [
            ("value", { view.stringValue = "6%" }),
            ("font", { view.font = .monospacedDigitSystemFont(ofSize: 11, weight: .bold) }),
            ("color", { view.textColor = .systemTeal }),
            ("alignment", { view.alignment = .right }),
            ("size", { view.setFrameSize(NSSize(width: 50, height: 14)) })
        ]

        for (name, change) in changes {
            change()
            let next = try image(of: view, .aqua)
            XCTAssertFalse(next === previous, "\(name) change must redraw")
            previous = next
        }
    }

    func testViewsRedrawForANewAppearanceAndReuseBothAfterwards() throws {
        for view in [makeTextView().view, makeSparkline().view] as [NSView] {
            let light = try image(of: view, .aqua)
            let dark = try image(of: view, .darkAqua)

            XCTAssertFalse(light === dark)
            XCTAssertTrue(try image(of: view, .aqua) === light)
            XCTAssertTrue(try image(of: view, .darkAqua) === dark)
        }
    }

    func testViewsRedrawWhenTheBackingScaleChanges() throws {
        let text = makeTextView()
        let sparkline = makeSparkline()
        for (view, window) in [(text.view as NSView, text.window), (sparkline.view, sparkline.window)] {
            let retina = try image(of: view, .aqua)
            window.scale = 3

            let next = try image(of: view, .aqua)

            XCTAssertFalse(next === retina)
            XCTAssertEqual((next as! CGImage).width, Int(view.bounds.width) * 3)
        }
    }

    func testSparklineKeepsOneImageUntilItsSizeChanges() throws {
        let (view, _) = makeSparkline()
        let first = try image(of: view, .aqua)

        view.needsDisplay = true
        XCTAssertTrue(try image(of: view, .aqua) === first)

        view.setFrameSize(NSSize(width: 52, height: 13))
        XCTAssertFalse(try image(of: view, .aqua) === first)
    }

    /// The path the status item takes: AppKit snapshots the hosted, layer-backed hierarchy.
    func testRepeatedSnapshotsDoNotRedrawUnchangedViews() throws {
        for (view, window) in [makeTextView() as (NSView, ScaledWindow), makeSparkline()] {
            window.appearance = NSAppearance(named: .darkAqua)
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let first = try contents(of: view)

            for _ in 0..<3 {
                view.cacheDisplay(in: view.bounds, to: bitmap)
                window.displayIfNeeded()
            }

            XCTAssertTrue(try contents(of: view) === first)
            XCTAssertTrue(hasVisiblePixels(bitmap))
        }
    }

    private func image(of view: NSView, _ name: NSAppearance.Name) throws -> AnyObject {
        let appearance = try XCTUnwrap(NSAppearance(named: name))
        appearance.performAsCurrentDrawingAppearance {
            view.updateLayer()
        }
        return try contents(of: view)
    }

    private func contents(of view: NSView) throws -> AnyObject {
        let contents = try XCTUnwrap(view.layer?.contents, "layer has no image") as AnyObject
        XCTAssertEqual(CFGetTypeID(contents), CGImage.typeID)
        return contents
    }

    private func hasVisiblePixels(_ bitmap: NSBitmapImageRep) -> Bool {
        (0..<bitmap.pixelsWide).contains { x in
            (0..<bitmap.pixelsHigh).contains { (bitmap.colorAt(x: x, y: $0)?.alphaComponent ?? 0) > 0.05 }
        }
    }

    private func makeTextView() -> (view: MenuBarStatusTextView, window: ScaledWindow) {
        let view = MenuBarStatusTextView(labelWithString: "5%")
        view.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        return (view, host(view, size: NSSize(width: 40, height: 14)))
    }

    private func makeSparkline() -> (view: MenuBarMetricSparklineView, window: ScaledWindow) {
        let view = MenuBarMetricSparklineView(
            series: [.init(role: .status, values: [0.2, 0.95, 0.5, 0.75])],
            kind: .cpu,
            statusColor: .systemGreen
        )
        view.translatesAutoresizingMaskIntoConstraints = true
        return (view, host(view, size: NSSize(width: 40, height: 13)))
    }

    private func host(_ view: NSView, size: NSSize) -> ScaledWindow {
        _ = NSApplication.shared
        let window = ScaledWindow(
            contentRect: NSRect(origin: .zero, size: NSSize(width: 80, height: 22)),
            styleMask: .borderless, backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        view.frame = NSRect(origin: .zero, size: size)
        view.wantsLayer = true
        window.contentView?.wantsLayer = true
        window.contentView?.addSubview(view)
        return window
    }
}
