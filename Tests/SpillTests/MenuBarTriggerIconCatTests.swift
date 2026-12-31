import AppKit
import XCTest
@testable import Spill

@MainActor
final class MenuBarTriggerIconCatTests: XCTestCase {
    func testEveryCatIsAMonochromeTemplateAtMenuBarSize() throws {
        for style in MenuBarTriggerIconStyle.allCases {
            for phase: CGFloat in [0, 0.1, 0.25, 0.47, 0.6, 0.76, 0.9] {
                let image = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: style, phase: phase))
                XCTAssertEqual(image.size, NSSize(width: 23, height: 18))
                XCTAssertEqual(
                    image.representations.map { [$0.pixelsWide, $0.pixelsHigh] }, [[23, 18], [46, 36]],
                    "\(style) carries its own bitmap for 1x and 2x displays"
                )
                XCTAssertTrue(image.isTemplate, "\(style) is tinted to the menu bar like an SF Symbol")

                let bitmap = try rasterize(image, scale: 2)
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
            let image = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: style))
            let light = try inkBrightness(of: image, appearance: .aqua)
            let dark = try inkBrightness(of: image, appearance: .darkAqua)
            XCTAssertLessThan(light, 0.4, "\(style) is dark ink on a light menu bar")
            XCTAssertGreaterThan(dark, 0.6, "\(style) is light ink on a dark menu bar")
        }
    }

    /// The motion starts from and returns to the resting pose, so it never jumps.
    func testEveryMotionStartsAndEndsInTheRestingPose() throws {
        for style in MenuBarTriggerIconStyle.allCases {
            let rest = try alpha(style: style, phase: 0)
            XCTAssertEqual(try alpha(style: style, phase: 1), rest, "\(style)")
            // The first and last poses sit close to rest; the widest one does not.
            for phase: CGFloat in [1.0 / 13, 12.0 / 13] {
                XCTAssertLessThan(try changedPixels(style: style, phase: phase, from: rest), 80, "\(style)")
            }
            XCTAssertGreaterThan(try changedPixels(style: style, phase: 4.0 / 13, from: rest), 4, "\(style) moves")
        }
    }

    /// The motion never pushes a cat into the edge of its canvas, where it would be clipped.
    func testNoPoseTouchesTheCanvasEdge() throws {
        for style in MenuBarTriggerIconStyle.allCases {
            for frame in 0...TriggerIconMotion.frameCount {
                let bytes = try alpha(style: style, phase: TriggerIconMotion.phase(frame: frame))
                for y in 0..<36 {
                    for x in 0..<46 where x == 0 || y == 0 || x == 45 || y == 35 {
                        XCTAssertLessThan(bytes[y * 46 + x], 128, "\(style) frame \(frame) at \(x),\(y)")
                    }
                }
            }
        }
    }

    /// Centered within a point, so the cat lines up with the symbols beside it.
    func testEveryCatSitsInTheVerticalMiddle() throws {
        for style in MenuBarTriggerIconStyle.allCases {
            let bytes = try alpha(style: style, phase: 0)
            let inked = (0..<36).filter { y in (0..<46).contains { bytes[y * 46 + $0] > 127 } }
            let middle = Double(try XCTUnwrap(inked.first) + XCTUnwrap(inked.last) + 1) / 2
            XCTAssertEqual(middle, 18, accuracy: 2, "\(style)")
        }
    }

    /// At 1x the eyes are cut as whole pixels, so they stay fully open rather than turning gray.
    func testOneXEyesAreCrispPixels() throws {
        let cases: [(style: MenuBarTriggerIconStyle, holes: [(Int, Int)], solid: [(Int, Int)])] = [
            // ᴗ ᴗ
            (.catLoaf, [(3, 9), (4, 10), (5, 9), (7, 9), (8, 10), (9, 9)], [(4, 9), (8, 9), (6, 9)]),
            // ^ ^
            (.catPawWash, [(7, 7), (8, 6), (9, 7), (11, 7), (12, 6), (13, 7)], [(8, 7), (12, 7), (10, 7)]),
        ]
        for (style, holes, solid) in cases {
            let image = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: style))
            let bitmap = try rasterize(image, scale: 1)
            for (x, y) in holes {
                XCTAssertEqual(try XCTUnwrap(bitmap.colorAt(x: x, y: y)).alphaComponent, 0, accuracy: 0.02,
                               "\(style) eye at \(x),\(y)")
            }
            for (x, y) in solid {
                XCTAssertEqual(try XCTUnwrap(bitmap.colorAt(x: x, y: y)).alphaComponent, 1, accuracy: 0.02,
                               "\(style) face at \(x),\(y)")
            }
        }
    }

    func testAnUnchangedPoseReusesOneImage() throws {
        for style in MenuBarTriggerIconStyle.allCases {
            let first = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: style))
            let second = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: style))
            XCTAssertTrue(first === second)
        }
    }

    private func changedPixels(style: MenuBarTriggerIconStyle, phase: CGFloat, from rest: [UInt8]) throws -> Int {
        zip(rest, try alpha(style: style, phase: phase)).filter { abs(Int($0) - Int($1)) > 64 }.count
    }

    private func alpha(style: MenuBarTriggerIconStyle, phase: CGFloat) throws -> [UInt8] {
        let image = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: style, phase: phase))
        let bitmap = try rasterize(image, scale: 2)
        return (0..<36).flatMap { y in
            (0..<46).map { x in UInt8((bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) * 255) }
        }
    }

    private func inkBrightness(of image: NSImage, appearance: NSAppearance.Name) throws -> CGFloat {
        let view = NSImageView(frame: NSRect(x: 0, y: 0, width: 23, height: 18))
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

    private func rasterize(_ image: NSImage, scale: Int) throws -> NSBitmapImageRep {
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(image.size.width) * scale, pixelsHigh: Int(image.size.height) * scale,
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
