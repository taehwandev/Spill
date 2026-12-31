import AppKit

/// Read-only status text without NSTextField's appearance-dependent control layout.
/// Status-item replicants may alternate drawing appearances for different displays.
@MainActor
final class MenuBarStatusTextView: NSView {
    var stringValue: String {
        didSet {
            guard stringValue != oldValue else { return }
            invalidateTextMetrics()
            setAccessibilityValue(stringValue)
        }
    }
    var font: NSFont? = .systemFont(ofSize: NSFont.systemFontSize) {
        didSet {
            guard font != oldValue else { return }
            invalidateTextMetrics()
        }
    }
    var textColor: NSColor? = .labelColor {
        didSet {
            if textColor != oldValue { invalidateImage() }
        }
    }
    var alignment: NSTextAlignment = .left {
        didSet {
            if alignment != oldValue { invalidateImage() }
        }
    }
    private var measuredSize: NSSize?

    private struct LayerImageKey: Hashable {
        let size: NSSize
        let scale: CGFloat
        let appearanceName: NSAppearance.Name
        /// Resolved, so a system color change under the same appearance name is picked up.
        let color: CGColor
    }

    private var layerImages = MenuBarLayerImageCache<LayerImageKey>()

    init(labelWithString string: String) {
        stringValue = string
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityValue(string)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var intrinsicContentSize: NSSize {
        if let measuredSize { return measuredSize }
        let size = (stringValue as NSString).size(withAttributes: [.font: resolvedFont])
        let measured = NSSize(width: ceil(size.width), height: ceil(size.height))
        measuredSize = measured
        return measured
    }

    override var wantsUpdateLayer: Bool { MenuBarLayerContents.isPreferred }

    override func updateLayer() {
        guard let layer else { return }
        let scale = max(window?.backingScaleFactor ?? 2, 2)
        layer.contentsScale = scale
        layer.contents = layerImage(scale: scale, appearance: .currentDrawing())
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }

    func layerImage(scale: CGFloat, appearance: NSAppearance) -> CGImage? {
        var color = CGColor.clear
        appearance.performAsCurrentDrawingAppearance {
            color = (textColor ?? .labelColor).cgColor
        }
        let key = LayerImageKey(size: bounds.size, scale: scale, appearanceName: appearance.name, color: color)
        return layerImages.image(for: key) {
            MenuBarLayerImageCache<LayerImageKey>.rasterize(
                size: bounds.size,
                scale: scale,
                appearance: appearance,
                draw: drawText
            )
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext,
              let image = layerImage(scale: max(abs(context.ctm.a), 1), appearance: .currentDrawing())
        else {
            return
        }
        context.draw(image, in: bounds)
    }

    private func drawText() {
        let size = intrinsicContentSize
        let x: CGFloat
        switch alignment {
        case .center: x = (bounds.width - size.width) / 2
        case .right: x = bounds.width - size.width
        default: x = 0
        }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: bounds).addClip()
        (stringValue as NSString).draw(
            at: NSPoint(x: x, y: (bounds.height - size.height) / 2),
            withAttributes: [.font: resolvedFont, .foregroundColor: textColor ?? .labelColor]
        )
        NSGraphicsContext.restoreGraphicsState()
    }

    private var resolvedFont: NSFont { font ?? .systemFont(ofSize: NSFont.systemFontSize) }

    private func invalidateTextMetrics() {
        measuredSize = nil
        invalidateIntrinsicContentSize()
        invalidateImage()
    }

    private func invalidateImage() {
        layerImages.removeAll()
        needsDisplay = true
    }
}
