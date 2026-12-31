import AppKit

@MainActor
enum MenuBarTriggerIconRenderer {
    private struct FrameKey: Hashable {
        let style: MenuBarTriggerIconStyle
        let phaseStep: Int
        let size: Double
    }

    /// Cats are template glyphs, so a frame depends only on style, phase, and size. The
    /// animator plays a fixed set of frames, which keeps this cache small and lets an
    /// unchanged pose reuse the same `NSImage` instance.
    private static let phaseStepsPerCycle: CGFloat = 10_000
    private static var frames: [FrameKey: NSImage] = [:]

    static func image(
        style: MenuBarTriggerIconStyle,
        phase: CGFloat = 0,
        size: CGFloat = 13
    ) -> NSImage? {
        guard size.isFinite, size > 0 else {
            return nil
        }

        let step = phase.isFinite ? Int((phase * phaseStepsPerCycle).rounded()) : 0
        let key = FrameKey(style: style, phaseStep: step, size: Double(size))
        if let cached = frames[key] {
            return cached
        }

        let image = render(style: style, phase: CGFloat(step) / phaseStepsPerCycle, size: size)
        frames[key] = image
        return image
    }

    private static func render(style: MenuBarTriggerIconStyle, phase: CGFloat, size: CGFloat) -> NSImage {
        // Drawn into the image's own buffer: the cats punch holes with `.clear`, which
        // must never reach the menu bar behind a lazily drawn image.
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        defer { image.unlockFocus() }
        NSGraphicsContext.current?.shouldAntialias = true

        MenuBarTriggerIconCatArt.draw(style, on: CharacterCanvas(size: size), phase: phase)
        image.isTemplate = true
        return image
    }
}
