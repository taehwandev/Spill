import AppKit

@MainActor
enum MenuBarLayerContents {
    /// Replaceable so tests can describe other display setups.
    static var screenScales: () -> [CGFloat] = { NSScreen.screens.map(\.backingScaleFactor) }

    /// Layer contents have one pixel scale, taken from the item's own window, while AppKit also
    /// snapshots the item for the other displays. Downsampling a 2x bitmap for a 1x display would
    /// soften it, so with such a display connected the views draw for each destination's scale.
    static var isPreferred: Bool {
        !screenScales().contains { $0 < 2 }
    }
}
