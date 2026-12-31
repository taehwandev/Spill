import AppKit

/// Bitmaps for status item content that is handed to its layer instead of being drawn each pass.
///
/// Any change inside a status item, such as one frame of the animated trigger icon, makes AppKit
/// snapshot the whole item again, several times per display. A view that draws in `draw(_:)` is
/// redrawn by every one of those passes. A view that supplies a finished image as its layer
/// contents is only composited (see `MenuBarLayerContents`); one that has to draw copies the same
/// image. Either way it rasterizes only when its value, size, scale or appearance changes.
///
/// Each display's menu bar can use a different appearance, so images are kept per appearance:
/// passes that alternate light and dark reuse both.
@MainActor
struct MenuBarLayerImageCache<Key: Hashable> {
    private static var maximumImageCount: Int { 4 }
    private var images: [Key: CGImage] = [:]

    mutating func image(for key: Key, render: () -> CGImage?) -> CGImage? {
        if let image = images[key] {
            return image
        }
        guard let image = render() else {
            return nil
        }
        if images.count >= Self.maximumImageCount {
            images.removeAll()
        }
        images[key] = image
        return image
    }

    mutating func removeAll() {
        images.removeAll()
    }

    /// Runs `draw` in a transparent bitmap of `size` points at `scale` pixels per point.
    static func rasterize(
        size: NSSize,
        scale: CGFloat,
        appearance: NSAppearance,
        draw: () -> Void
    ) -> CGImage? {
        let pixelsWide = Int((size.width * scale).rounded(.up))
        let pixelsHigh = Int((size.height * scale).rounded(.up))
        guard pixelsWide > 0, pixelsHigh > 0,
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: pixelsWide,
                  height: pixelsHigh,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            return nil
        }
        context.scaleBy(x: scale, y: scale)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        appearance.performAsCurrentDrawingAppearance {
            draw()
        }
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }
}
