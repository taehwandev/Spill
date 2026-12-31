import AppKit

@MainActor
enum MenuBarTriggerIconRenderer {
    private struct FrameKey: Hashable {
        let style: MenuBarTriggerIconStyle
        let phaseStep: Int
        let height: Double
    }

    /// Cat size in the menu bar. The art is drawn on a 23:18 canvas.
    static let menuBarSize = NSSize(width: 23, height: 18)

    /// Cats are template glyphs, so a frame depends only on style, phase, and size. The
    /// animator plays a fixed set of frames, which keeps this cache small and lets an
    /// unchanged pose reuse the same `NSImage` instance.
    private static let phaseStepsPerCycle: CGFloat = 10_000
    private static var frames: [FrameKey: NSImage] = [:]

    static func size(height: CGFloat) -> NSSize {
        NSSize(width: (height * menuBarSize.width / menuBarSize.height).rounded(), height: height)
    }

    static func image(
        style: MenuBarTriggerIconStyle,
        phase: CGFloat = 0,
        height: CGFloat = menuBarSize.height
    ) -> NSImage? {
        guard height.isFinite, height > 0 else {
            return nil
        }

        let step = phase.isFinite ? Int((phase * phaseStepsPerCycle).rounded()) : 0
        let key = FrameKey(style: style, phaseStep: step, height: Double(height))
        if let cached = frames[key] {
            return cached
        }

        let image = render(style: style, phase: CGFloat(step) / phaseStepsPerCycle, height: height)
        frames[key] = image
        return image
    }

    /// One bitmap per display scale, so AppKit hands a 1x display its own pixel-fitted cat
    /// instead of a downsampled 2x one. The cats punch holes with `.clear`, which must never
    /// reach the menu bar behind a lazily drawn image.
    private static func render(style: MenuBarTriggerIconStyle, phase: CGFloat, height: CGFloat) -> NSImage? {
        let size = size(height: height)
        let image = NSImage(size: size)
        for scale: CGFloat in [1, 2] {
            guard let bitmap = NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: Int((size.width * scale).rounded(.up)),
                pixelsHigh: Int((size.height * scale).rounded(.up)),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ) else {
                return nil
            }
            bitmap.size = size
            guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
                return nil
            }

            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            NSGraphicsContext.current = context
            context.shouldAntialias = true
            let canvas = CatCanvas(height: height, isPixelFitted: scale == 1 && height == menuBarSize.height)
            MenuBarTriggerIconCatArt.draw(style, on: canvas, phase: phase)
            image.addRepresentation(bitmap)
        }
        image.isTemplate = true
        return image
    }
}
