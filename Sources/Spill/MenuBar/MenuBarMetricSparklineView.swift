import AppKit

@MainActor
final class MenuBarMetricSparklineView: NSView {
    struct RenderedSeries {
        let values: [Double]
        let color: NSColor
    }

    struct RenderCacheKey: Hashable {
        let size: NSSize
        let scale: CGFloat
        let appearanceName: NSAppearance.Name
    }

    let series: [RenderedSeries]
    let kind: MenuBarStatusSegment.Kind
    private(set) var renderCacheKey: RenderCacheKey?
    private var layerImages = MenuBarLayerImageCache<RenderCacheKey>()

    var scaleFactor: CGFloat {
        return window?.backingScaleFactor ?? 2.0
    }

    init(series: [MenuBarStatusSegment.GraphSeries], kind: MenuBarStatusSegment.Kind, statusColor: NSColor) {
        self.kind = kind
        let finiteSeries = series.map { graphSeries in
            (
                role: graphSeries.role,
                values: graphSeries.values.filter(\.isFinite).map { max($0, 0) }
            )
        }
        let relativePeak = finiteSeries
            .filter { $0.role != .status }
            .flatMap { $0.values }
            .max() ?? 0

        self.series = finiteSeries.map {
            RenderedSeries(
                values: Self.normalizedValues(
                    $0.values,
                    role: $0.role,
                    relativePeak: relativePeak
                ),
                color: Self.color(for: $0.role, statusColor: statusColor)
            )
        }
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The bars and gradients are rasterized once per size/scale/appearance and handed to the
    /// layer (see `MenuBarLayerImageCache`). AppKit already marks the view for display on a real
    /// appearance change, so this view deliberately does not override
    /// `viewDidChangeEffectiveAppearance`; setting `needsDisplay` there fed back into another
    /// replicant pass on multi-display setups and kept the main thread redrawing continuously.
    override var wantsUpdateLayer: Bool { MenuBarLayerContents.isPreferred }

    override func updateLayer() {
        guard let layer else { return }
        let scale = max(scaleFactor, 2.0)
        layer.contentsScale = scale
        layer.contents = layerImage(scale: scale, appearance: .currentDrawing())
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }

    func layerImage(scale: CGFloat, appearance: NSAppearance) -> CGImage? {
        guard bounds.width > 0, bounds.height > 0 else {
            return nil
        }

        let key = RenderCacheKey(size: bounds.size, scale: scale, appearanceName: appearance.name)
        renderCacheKey = key
        return layerImages.image(for: key) {
            MenuBarLayerImageCache<RenderCacheKey>.rasterize(
                size: bounds.size,
                scale: scale,
                appearance: appearance,
                draw: drawContent
            )
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let image = layerImage(scale: max(scaleFactor, 2.0), appearance: .currentDrawing()),
              let context = NSGraphicsContext.current?.cgContext
        else {
            return
        }
        context.draw(image, in: bounds)
    }

    private func drawContent() {
        drawFrame()

        switch kind {
        case .cpu:
            drawCPUCores()
        case .network:
            drawNetworkWaves()
        default:
            drawMemoryWave()
        }
    }
}
