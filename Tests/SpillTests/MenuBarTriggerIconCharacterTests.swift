import AppKit
import XCTest
@testable import Spill

@MainActor
final class MenuBarTriggerIconCharacterTests: XCTestCase {
    private let characterStyles: [MenuBarTriggerIconStyle] = [.dropCat, .dropBunny, .dropFish]
    private let colorKittenStyles: [MenuBarTriggerIconStyle] = [
        .kittenCream, .kittenCheese, .kittenGray, .kittenCalico
    ]

    func testEveryCharacterRendersAtMenuBarSize() throws {
        for style in characterStyles {
            for phase: CGFloat in [0, 0.25, 0.5, 0.75, 0.99] {
                let image = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: style, phase: phase, size: 13))
                XCTAssertEqual(image.size, NSSize(width: 13, height: 13))
                XCTAssertTrue(image.isTemplate, "\(style) is tinted to the menu bar like an SF Symbol")
            }
        }
    }

    func testEveryColorKittenRendersFullColorWithin26x18Bounds() throws {
        for style in colorKittenStyles {
            let image = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: style, phase: 0, size: 18))
            XCTAssertEqual(image.size, NSSize(width: 26, height: 18))
            XCTAssertLessThanOrEqual(image.size.width, 26)
            XCTAssertLessThanOrEqual(image.size.height, 18)
            XCTAssertFalse(image.isTemplate, "\(style) must be a non-template full-color image")

            let bitmap = try rasterize(image, scale: 2)
            var coloredPixels = 0
            var darkOutlinePixels = 0
            var brightFurPixels = 0
            for x in 0..<bitmap.pixelsWide {
                for y in 0..<bitmap.pixelsHigh {
                    guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                          color.alphaComponent > 0.8
                    else { continue }
                    let r = color.redComponent
                    let g = color.greenComponent
                    let b = color.blueComponent
                    if max(abs(r - g), abs(g - b), abs(r - b)) > 0.05 {
                        coloredPixels += 1
                    }
                    let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
                    if luminance < 0.3 { darkOutlinePixels += 1 }
                    if luminance > 0.65 { brightFurPixels += 1 }
                }
            }
            XCTAssertGreaterThan(coloredPixels, 50, "\(style) must render colored pixels")
            XCTAssertGreaterThan(darkOutlinePixels, 30, "\(style) must keep dark outline for light menu bars")
            XCTAssertGreaterThan(brightFurPixels, 50, "\(style) must keep bright fur for dark menu bars")
        }
    }

    func testColorKittensLoopSeamlesslyAtCycleBoundaries() throws {
        for style in colorKittenStyles {
            let pose = try XCTUnwrap(style.kittenPose)
            let startState = MenuBarTriggerIconKittenRenderer.poseState(for: pose, frameIndex: 0)
            let endState = MenuBarTriggerIconKittenRenderer.poseState(
                for: pose,
                frameIndex: MenuBarTriggerIconKittenRenderer.frameCount
            )
            XCTAssertEqual(startState, endState, "\(style) must match rest pose at phase 0 and 1")

            let startImage = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: style, phase: 0, size: 18))
            let endImage = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: style, phase: 1, size: 18))
            XCTAssertTrue(startImage === endImage, "\(style) phase 0 and 1 must reuse identical rest image")

            let distinctStates = Set((0..<MenuBarTriggerIconKittenRenderer.frameCount).map {
                MenuBarTriggerIconKittenRenderer.poseState(for: pose, frameIndex: $0)
            })
            XCTAssertGreaterThan(distinctStates.count, 10, "\(style) must animate through distinct frames")
        }
    }

    func testColorKittensReuseCachedImageAcrossIdleFrames() throws {
        for style in colorKittenStyles {
            let rest0 = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: style, phase: 0, size: 18))
            let rest5 = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: style, phase: 5.0 / 72.0, size: 18))
            XCTAssertTrue(rest0 === rest5, "\(style) must return the same image during rest frames")
        }

        // K3 loaf holds a constant sleeping pose across frames 28...40.
        let nap28 = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: .kittenGray, phase: 28.0 / 72.0, size: 18))
        let nap35 = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: .kittenGray, phase: 35.0 / 72.0, size: 18))
        XCTAssertTrue(nap28 === nap35, "Gray kitten must reuse one image across its sleeping plateau")
    }

    func testColorKittenImagesDrawOffTheMainThread() throws {
        for pose in MenuBarTriggerIconKittenRenderer.Pose.allCases {
            nonisolated(unsafe) let image = try XCTUnwrap(
                MenuBarTriggerIconKittenRenderer.image(pose: pose, phase: 0.3, size: 18)
            )
            let drawn = expectation(description: "\(pose) drawn")
            DispatchQueue.global().async { @Sendable in
                XCTAssertNotNil(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
                drawn.fulfill()
            }
            wait(for: [drawn], timeout: 5)
        }
    }

    private func rasterize(_ image: NSImage, scale: CGFloat) throws -> NSBitmapImageRep {
        let pixelsWide = Int((image.size.width * scale).rounded())
        let pixelsHigh = Int((image.size.height * scale).rounded())
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: pixelsWide,
                pixelsHigh: pixelsHigh,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            )
        )
        rep.size = image.size
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: image.size))
        return rep
    }

    /// The burst ends at phase 1 and the animator parks at phase 0, so both
    /// must be the same still pose or the icon would jump when a burst ends.
    func testMotionReturnsToRestAtBothEndsOfABurst() {
        XCTAssertEqual(MenuBarTriggerIconCharacterRenderer.envelope(0), 0, accuracy: 1e-9)
        XCTAssertEqual(MenuBarTriggerIconCharacterRenderer.envelope(1), 0, accuracy: 1e-9)
        XCTAssertEqual(MenuBarTriggerIconCharacterRenderer.swing(0), 0, accuracy: 1e-9)
        XCTAssertEqual(MenuBarTriggerIconCharacterRenderer.swing(1), 0, accuracy: 1e-9)
        XCTAssertFalse(MenuBarTriggerIconCharacterRenderer.isBlinking(0))
        XCTAssertGreaterThan(abs(MenuBarTriggerIconCharacterRenderer.swing(0.125)), 0.3)
    }

    /// The cat loops without pausing, so the last frame of a loop must flow
    /// into the first: the tail is at the same angle at phase 0 and 1, and
    /// it sways well away from rest in between.
    func testCatTailLoopsSeamlessly() {
        XCTAssertEqual(MenuBarTriggerIconCharacterRenderer.tailSway(0), 0, accuracy: 1e-9)
        XCTAssertEqual(MenuBarTriggerIconCharacterRenderer.tailSway(1), 0, accuracy: 1e-9)
        XCTAssertEqual(MenuBarTriggerIconCharacterRenderer.tailSway(1.0 / 16), 1, accuracy: 1e-9)
        XCTAssertFalse(MenuBarTriggerIconCharacterRenderer.isCatBlinking(0))
        XCTAssertTrue(MenuBarTriggerIconCharacterRenderer.isCatBlinking(0.61))
    }

    /// Set SPILL_TRIGGER_CHARACTER_DIR to write a frame strip per character
    /// (large and menu bar size) for visual review.
    func testWritesFrameStripsWhenRequested() throws {
        guard let output = ProcessInfo.processInfo.environment["SPILL_TRIGGER_CHARACTER_DIR"] else {
            throw XCTSkip("Set SPILL_TRIGGER_CHARACTER_DIR to write character frame strips")
        }
        let directory = URL(fileURLWithPath: output)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let phases: [CGFloat] = [0, 0.08, 0.16, 0.25, 0.4, 0.56, 0.7, 0.85]

        for style in characterStyles {
            for size: CGFloat in [96, 26] {
                let strip = NSImage(size: NSSize(width: size * CGFloat(phases.count), height: size))
                strip.lockFocus()
                NSColor(calibratedWhite: 0.90, alpha: 1).setFill()
                NSRect(origin: .zero, size: strip.size).fill()
                for (index, phase) in phases.enumerated() {
                    let frame = try XCTUnwrap(MenuBarTriggerIconRenderer.image(style: style, phase: phase, size: size))
                    frame.draw(in: NSRect(x: size * CGFloat(index), y: 0, width: size, height: size))
                }
                strip.unlockFocus()
                let data = try XCTUnwrap(strip.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?
                    .representation(using: .png, properties: [:]))
                try data.write(to: directory.appendingPathComponent("\(style.rawValue)-\(Int(size)).png"))
            }
        }
    }
}
