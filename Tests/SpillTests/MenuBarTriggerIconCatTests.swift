import AppKit
import XCTest
@testable import Spill

@MainActor
final class MenuBarTriggerIconCatTests: XCTestCase {
    func testEveryCatIsAMonochromeTemplateAtMenuBarSize() throws {
        for style in MenuBarTriggerIconStyle.allCases {
            for phase: CGFloat in [0, 0.1, 0.25, 0.47, 0.6, 0.76, 0.9] {
                let image = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: style, phase: phase, size: 18))
                XCTAssertEqual(image.size, NSSize(width: 18, height: 18))
                XCTAssertTrue(image.isTemplate, "\(style) is tinted to the menu bar like an SF Symbol")

                let bitmap = try rasterize(image, pixels: 36)
                var inked = 0
                for x in 0..<bitmap.pixelsWide {
                    for y in 0..<bitmap.pixelsHigh {
                        guard let color = bitmap.colorAt(x: x, y: y), color.alphaComponent > 0.5 else { continue }
                        inked += 1
                        XCTAssertLessThan(
                            max(color.redComponent, color.greenComponent, color.blueComponent), 0.02,
                            "\(style) carries shape in alpha only"
                        )
                    }
                }
                XCTAssertGreaterThan(inked, 150, "\(style) at \(phase)")
            }
        }
    }

    /// AppKit colors a template image from the appearance it sits in, which is what keeps the
    /// cats legible on light, dark, and highlighted menu bars.
    func testMenuBarAppearanceColorsTheCats() throws {
        for style in MenuBarTriggerIconStyle.allCases {
            let image = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: style, size: 18))
            let light = try inkBrightness(of: image, appearance: .aqua)
            let dark = try inkBrightness(of: image, appearance: .darkAqua)
            XCTAssertLessThan(light, 0.4, "\(style) is dark ink on a light menu bar")
            XCTAssertGreaterThan(dark, 0.6, "\(style) is light ink on a dark menu bar")
        }
    }

    /// A clip starts from and returns to the pose the icon rests in, so motion never jumps.
    func testEveryClipStartsAndEndsInTheRestingPose() throws {
        for style in MenuBarTriggerIconStyle.allCases {
            let rest = try alpha(style: style, phase: 0)
            let motion = TriggerIconMotion.forStyle(style)
            for (index, clip) in motion.clips.enumerated() {
                for edge in [clip.lowerBound, clip.upperBound] {
                    let difference = zip(rest, try alpha(style: style, phase: edge))
                        .map { abs(Int($0) - Int($1)) }.max() ?? 255
                    XCTAssertLessThanOrEqual(difference, 8, "\(style) clip \(index) edge \(edge)")
                }
                let middle = try alpha(
                    style: style,
                    phase: motion.phase(clip: index, frame: motion.frameCount(clip: index) / 3)
                )
                XCTAssertNotEqual(middle, rest, "\(style) clip \(index) must move")
            }
        }
    }

    func testAnUnchangedPoseReusesOneImage() throws {
        for style in MenuBarTriggerIconStyle.allCases {
            let first = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: style, size: 18))
            let second = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: style, size: 18))
            XCTAssertTrue(first === second)
        }
    }

    private func alpha(style: MenuBarTriggerIconStyle, phase: CGFloat) throws -> [UInt8] {
        let image = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: style, phase: phase, size: 18))
        let bitmap = try rasterize(image, pixels: 36)
        return (0..<36).flatMap { y in
            (0..<36).map { x in UInt8((bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) * 255) }
        }
    }

    private func inkBrightness(of image: NSImage, appearance: NSAppearance.Name) throws -> CGFloat {
        let view = NSImageView(frame: NSRect(x: 0, y: 0, width: 18, height: 18))
        view.image = image
        view.appearance = try XCTUnwrap(NSAppearance(named: appearance))
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        var total: CGFloat = 0
        var count: CGFloat = 0
        for x in 0..<bitmap.pixelsWide {
            for y in 0..<bitmap.pixelsHigh {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                      color.alphaComponent > 0.5
                else { continue }
                total += (color.redComponent + color.greenComponent + color.blueComponent) / 3
                count += 1
            }
        }
        XCTAssertGreaterThan(count, 0)
        return total / max(count, 1)
    }

    private func rasterize(_ image: NSImage, pixels: Int) throws -> NSBitmapImageRep {
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            )
        )
        rep.size = image.size
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: image.size))
        return rep
    }
}
