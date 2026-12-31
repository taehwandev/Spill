import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import XCTest
@testable import Spill

/// Renders the real SwiftUI Menu Bar Preferences screen and AppKit menu bar strip
/// to PNG files when `SPILL_SETTINGS_PREVIEW_DIR` is set, using an isolated
/// `UserDefaults` suite so user preferences are never touched.
@MainActor
final class MenuBarSettingsVisualPreviewTests: XCTestCase {
    func testRenderMenuBarSettingsPreviewWhenRequested() throws {
        guard let outputPath = ProcessInfo.processInfo.environment["SPILL_SETTINGS_PREVIEW_DIR"] else {
            throw XCTSkip("Set SPILL_SETTINGS_PREVIEW_DIR to render visual preview images")
        }
        let prefix = ProcessInfo.processInfo.environment["SPILL_SETTINGS_PREVIEW_PREFIX"] ?? "after"
        let directory = URL(fileURLWithPath: outputPath)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        _ = NSApplication.shared

        let suiteName = "dev.spill.tests.visual-preview.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = SpillSettings(defaults: defaults)
        settings.enabledMenuBarStatusItems = [.caffeine, .cpu, .memory, .ai]

        let navigationState = PreferencesNavigationState()
        navigationState.selectedTab = .menuBar

        let appearances: [(suffix: String, name: NSAppearance.Name, scheme: ColorScheme, bg: NSColor)] = [
            ("light", .aqua, .light, NSColor(calibratedRed: 0.96, green: 0.965, blue: 0.975, alpha: 1)),
            ("dark", .darkAqua, .dark, NSColor(calibratedRed: 0.13, green: 0.135, blue: 0.15, alpha: 1))
        ]

        let languages: [(code: String, language: SpillAppLanguage)] = [
            ("ko", .korean),
            ("en", .english),
            ("ja", .japanese)
        ]
        for (code, language) in languages {
            settings.appLanguage = language
            for entry in appearances {
                let rootView = makePreferencesPreviewShell(
                    settings: settings,
                    navigationState: navigationState,
                    colorScheme: entry.scheme,
                    backgroundColor: entry.bg
                )
                let data = try renderSwiftUIView(
                    rootView,
                    width: 720,
                    appearanceName: entry.name,
                    backgroundColor: entry.bg
                )
                let fileURL = directory.appendingPathComponent("\(prefix)-\(code)-\(entry.suffix).png")
                try data.write(to: fileURL, options: .atomic)
                XCTAssertGreaterThan(data.count, 5_000)
            }
        }
    }

    func testRenderLiveMenuBarCatsWhenRequested() throws {
        guard let outputPath = ProcessInfo.processInfo.environment["SPILL_SETTINGS_PREVIEW_DIR"] else {
            throw XCTSkip("Set SPILL_SETTINGS_PREVIEW_DIR to render live menu bar cat previews")
        }
        let directory = URL(fileURLWithPath: outputPath)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        _ = NSApplication.shared

        let themes: [(filename: String, appearance: NSAppearance.Name, barFill: NSColor, pressed: Bool)] = [
            ("menubar-light.png", .aqua, NSColor(calibratedRed: 0.91, green: 0.93, blue: 0.95, alpha: 1), false),
            ("menubar-dark.png", .darkAqua, NSColor(calibratedRed: 0.16, green: 0.17, blue: 0.21, alpha: 1), false),
            ("menubar-pressed-light.png", .aqua, NSColor(calibratedRed: 0.91, green: 0.93, blue: 0.95, alpha: 1), true),
            ("menubar-pressed-dark.png", .darkAqua, NSColor(calibratedRed: 0.16, green: 0.17, blue: 0.21, alpha: 1), true)
        ]

        for theme in themes {
            for scale in [1, 2] {
                let png = try renderMenuBarComparisonSheet(
                    styles: MenuBarTriggerIconStyle.allCases.map { ($0.title(appLanguage: .korean), $0) },
                    appearanceName: theme.appearance,
                    barFill: theme.barFill,
                    pressed: theme.pressed,
                    scale: CGFloat(scale)
                )
                let filename = theme.filename.replacingOccurrences(of: ".png", with: "-\(scale)x.png")
                try png.write(to: directory.appendingPathComponent(filename), options: .atomic)
                XCTAssertGreaterThan(png.count, 1_000)
            }
        }
    }

    /// The vertical, compact, and split-group presentations with each cat.
    func testRenderCatLayoutsWhenRequested() throws {
        guard let outputPath = ProcessInfo.processInfo.environment["SPILL_SETTINGS_PREVIEW_DIR"] else {
            throw XCTSkip("Set SPILL_SETTINGS_PREVIEW_DIR to render cat layout previews")
        }
        let directory = URL(fileURLWithPath: outputPath)
        _ = NSApplication.shared
        let appearance = try XCTUnwrap(NSAppearance(named: .darkAqua))

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 620, height: 142))
        container.appearance = appearance
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor(calibratedRed: 0.16, green: 0.17, blue: 0.21, alpha: 1).cgColor
        let window = NSWindow(contentRect: container.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.contentView = container

        appearance.performAsCurrentDrawingAppearance {
            for (row, style) in MenuBarTriggerIconStyle.allCases.enumerated() {
                let segments = makeSampleMenuBarSegments(triggerStyle: style)
                let (caffeine, trigger) = (segments[0], segments[1])
                let metrics = segments.dropFirst(2)
                let views = [
                    // Vertical
                    MenuBarStatusContentView(segments: segments, layoutStyle: .stacked),
                    // Compact
                    MenuBarStatusContentView(
                        segments: [caffeine.badgeMenuBarSegment(), trigger]
                            + metrics.map { $0.valueOnlyMenuBarSegment() },
                        groupsMainCaffeine: true
                    ),
                    // Split groups: the main item on its own
                    MenuBarStatusContentView(segments: [caffeine, trigger]),
                    MenuBarStatusContentView(segments: [trigger]),
                ]
                var x: CGFloat = 14
                for view in views {
                    view.translatesAutoresizingMaskIntoConstraints = true
                    view.appearance = appearance
                    let size = view.intrinsicContentSize
                    view.frame = NSRect(
                        origin: NSPoint(x: x, y: 142 - 32 * CGFloat(row + 1)), size: size
                    )
                    container.addSubview(view)
                    x += size.width + 28
                }
            }
        }
        container.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        let png = try snapshotView(container, appearance: appearance)
        try png.write(to: directory.appendingPathComponent("layouts-dark-2x.png"), options: .atomic)
    }

    /// One GIF per cat: the motion at its real frame rate, with the long rest shortened to 1.5s.
    func testRenderCatMotionGIFsWhenRequested() throws {
        guard let outputPath = ProcessInfo.processInfo.environment["SPILL_SETTINGS_PREVIEW_DIR"] else {
            throw XCTSkip("Set SPILL_SETTINGS_PREVIEW_DIR to render cat motion GIFs")
        }
        let directory = URL(fileURLWithPath: outputPath)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        for style in MenuBarTriggerIconStyle.allCases {
            var frames: [(phase: CGFloat, delay: Double)] = [(0, 1.5)]
            frames += (1..<TriggerIconMotion.frameCount).map {
                (TriggerIconMotion.phase(frame: $0), TriggerIconMotion.frameInterval)
            }
            let url = directory.appendingPathComponent("\(style.rawValue).gif")
            let destination = try XCTUnwrap(
                CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames.count, nil)
            )
            CGImageDestinationSetProperties(
                destination,
                [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary
            )
            for frame in frames {
                CGImageDestinationAddImage(
                    destination,
                    try gifFrame(style: style, phase: frame.phase),
                    [kCGImagePropertyGIFDictionary: [
                        kCGImagePropertyGIFDelayTime: frame.delay,
                        kCGImagePropertyGIFUnclampedDelayTime: frame.delay
                    ]] as CFDictionary
                )
            }
            XCTAssertTrue(CGImageDestinationFinalize(destination))
        }
    }

    /// Dark and light tiles, each with a large cat and the 2x and 1x menu bar bitmaps.
    private func gifFrame(style: MenuBarTriggerIconStyle, phase: CGFloat) throws -> CGImage {
        let width = 440
        let height = 200
        let context = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)

        for (index, isDark) in [true, false].enumerated() {
            let originX = CGFloat(index) * 220
            NSColor(white: isDark ? 0.14 : 0.93, alpha: 1).setFill()
            NSRect(x: originX, y: 0, width: 220, height: 200).fill()
            // The 18pt bitmaps are drawn pixel for pixel: 46x36 for 2x, 23x18 for 1x.
            let tiles: [(height: CGFloat, representation: Int, rect: NSRect)] = [
                (130, 1, NSRect(x: 27, y: 60, width: 166, height: 130)),
                (18, 1, NSRect(x: 50, y: 14, width: 46, height: 36)),
                (18, 0, NSRect(x: 140, y: 23, width: 23, height: 18)),
            ]
            for tile in tiles {
                let glyph = try XCTUnwrap(MenuBarTriggerIconRenderer.image(
                    style: style, phase: phase, height: tile.height
                ))
                let bitmap = try XCTUnwrap(glyph.representations[tile.representation] as? NSBitmapImageRep)
                let tinted = NSImage(size: tile.rect.size, flipped: false) { rect in
                    bitmap.draw(in: rect)
                    NSColor(white: isDark ? 0.96 : 0.10, alpha: 1).setFill()
                    rect.fill(using: .sourceAtop)
                    return true
                }
                tinted.draw(in: NSOffsetRect(tile.rect, originX, 0))
            }
        }
        return try XCTUnwrap(context.makeImage())
    }

    private func renderMenuBarComparisonSheet(
        styles: [(label: String, style: MenuBarTriggerIconStyle)],
        appearanceName: NSAppearance.Name,
        barFill: NSColor,
        pressed: Bool,
        scale: CGFloat
    ) throws -> Data {
        let appearance = try XCTUnwrap(NSAppearance(named: appearanceName))
        let rowHeight: CGFloat = 32
        let padding: CGFloat = 14
        let sheetWidth: CGFloat = 520
        let sheetHeight = padding * 2 + rowHeight * CGFloat(styles.count)

        let container = NSView(frame: NSRect(x: 0, y: 0, width: sheetWidth, height: sheetHeight))
        let window = FixedScaleWindow(
            contentRect: container.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.fixedScale = scale
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        container.appearance = appearance
        container.wantsLayer = true
        container.layer?.backgroundColor = (appearanceName == .aqua
            ? NSColor(calibratedWhite: 0.98, alpha: 1)
            : NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.14, alpha: 1)).cgColor
        window.contentView = container

        appearance.performAsCurrentDrawingAppearance {
            for (index, entry) in styles.enumerated() {
                let rowY = sheetHeight - padding - rowHeight * CGFloat(index + 1)

                let labelField = NSTextField(labelWithString: entry.label)
                labelField.font = .systemFont(ofSize: 12, weight: .semibold)
                labelField.textColor = appearanceName == .aqua ? .labelColor : .white
                labelField.frame = NSRect(x: padding, y: rowY + 7, width: 72, height: 18)
                container.addSubview(labelField)

                let barRect = NSRect(x: padding + 78, y: rowY + 3, width: sheetWidth - padding * 2 - 78, height: 26)
                let barView = NSView(frame: barRect)
                barView.appearance = appearance
                barView.wantsLayer = true
                barView.layer?.backgroundColor = barFill.cgColor
                barView.layer?.cornerRadius = 6
                container.addSubview(barView)

                let contentView = MenuBarStatusContentView(
                    segments: makeSampleMenuBarSegments(triggerStyle: entry.style),
                    layoutStyle: .inline,
                    textFontSize: 13.5,
                    textIsBold: false
                )
                contentView.appearance = appearance
                let contentSize = contentView.intrinsicContentSize
                let pillFrame = NSRect(
                    x: barRect.width - contentSize.width - 54,
                    y: (barRect.height - contentSize.height) / 2,
                    width: contentSize.width,
                    height: contentSize.height
                )
                if pressed {
                    let highlight = NSView(frame: pillFrame.insetBy(dx: -4, dy: -1))
                    highlight.wantsLayer = true
                    highlight.layer?.backgroundColor = (appearanceName == .aqua
                        ? NSColor.black.withAlphaComponent(0.14)
                        : NSColor.white.withAlphaComponent(0.22)).cgColor
                    highlight.layer?.cornerRadius = 5
                    barView.addSubview(highlight)
                }
                contentView.frame = pillFrame
                barView.addSubview(contentView)
                contentView.layoutSubtreeIfNeeded()

                let clockLabel = NSTextField(labelWithString: "9:41")
                clockLabel.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
                clockLabel.textColor = appearanceName == .aqua
                    ? NSColor.black.withAlphaComponent(0.85)
                    : NSColor.white.withAlphaComponent(0.90)
                clockLabel.alignment = .right
                clockLabel.frame = NSRect(x: barRect.width - 46, y: 5, width: 38, height: 16)
                barView.addSubview(clockLabel)
            }
        }

        container.layoutSubtreeIfNeeded()
        window.displayIfNeeded()

        return try snapshotView(container, appearance: appearance, scale: scale)
    }

    private func makeSampleMenuBarSegments(triggerStyle: MenuBarTriggerIconStyle) -> [MenuBarStatusSegment] {
        let caffeine = MenuBarStatusSegment(
            kind: .caffeine,
            title: "Caffeine",
            shortTitle: "CAF",
            value: "",
            displayText: "",
            usageRatio: 0,
            state: .active,
            symbolName: "cup.and.saucer.fill"
        )
        let trigger = MenuBarStatusSegment(
            kind: .trigger,
            title: "Spill",
            shortTitle: "Spill",
            value: "",
            displayText: "",
            usageRatio: 0,
            state: .normal,
            symbolName: triggerStyle.symbolName,
            visualStyle: .trigger(triggerStyle),
            animates: false
        )
        let cpu = MenuBarStatusSegment(
            kind: .cpu,
            title: "CPU",
            shortTitle: "CPU",
            value: "24.0%",
            displayText: "CPU 24.0%",
            usageRatio: 0.24,
            state: .normal,
            symbolName: "cpu"
        )
        let memoryChart = MenuBarStatusSegment(
            kind: .memory,
            title: "Memory",
            shortTitle: "MEM",
            value: "62.0%",
            displayText: "MEM 62.0%",
            usageRatio: 0.62,
            state: .normal,
            symbolName: "memorychip",
            graphSeries: [.init(role: .status, values: [0.42, 0.51, 0.55, 0.58, 0.62])]
        ).chartMenuBarSegment()
        let ai = MenuBarStatusSegment(
            kind: .ai,
            title: "AI",
            shortTitle: "AI",
            value: "1.44M",
            displayText: "AI 1.44M",
            usageRatio: 0,
            state: .normal,
            symbolName: "sparkles"
        )
        return [caffeine, trigger, cpu, memoryChart, ai]
    }

    private func makePreferencesPreviewShell(
        settings: SpillSettings,
        navigationState: PreferencesNavigationState,
        colorScheme: ColorScheme,
        backgroundColor: NSColor
    ) -> some View {
        let language = settings.appLanguage
        return HStack(alignment: .top, spacing: 0) {
            PreferencesSidebarView(
                language: language,
                currentVersion: "26.47.1",
                navigationState: navigationState
            )

            Divider()
                .background(Color.primary.opacity(0.08))

            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(PreferencesL10n.text(navigationState.selectedTab.pageTitleKey, appLanguage: language))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.primary)
                    Spacer()
                }
                .padding(.horizontal, 24)
                .padding(.top, 20)
                .padding(.bottom, 14)

                MenuBarPreferencesSection(
                    settings: settings,
                    language: language
                )
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(width: 720, alignment: .topLeading)
        .background(Color(nsColor: backgroundColor))
        .environment(\.colorScheme, colorScheme)
    }

    private func renderSwiftUIView<V: View>(
        _ view: V,
        width: CGFloat,
        appearanceName: NSAppearance.Name,
        backgroundColor: NSColor
    ) throws -> Data {
        let appearance = try XCTUnwrap(NSAppearance(named: appearanceName))
        let hostingView = NSHostingView(rootView: view)
        hostingView.appearance = appearance

        let fittingSize = hostingView.fittingSize
        let height = max(560, ceil(fittingSize.height))
        let size = NSSize(width: width, height: height)

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.backgroundColor = backgroundColor
        hostingView.frame = NSRect(origin: .zero, size: size)
        window.contentView = hostingView
        hostingView.layoutSubtreeIfNeeded()
        window.displayIfNeeded()

        return try snapshotView(hostingView, appearance: appearance)
    }

    private func snapshotView(_ view: NSView, appearance: NSAppearance, scale: CGFloat = 2) throws -> Data {
        let pixelWidth = Int(view.bounds.width * scale)
        let pixelHeight = Int(view.bounds.height * scale)
        let rep = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil,
                pixelsWide: pixelWidth,
                pixelsHigh: pixelHeight,
                bitsPerSample: 8,
                samplesPerPixel: 4,
                hasAlpha: true,
                isPlanar: false,
                colorSpaceName: .deviceRGB,
                bytesPerRow: 0,
                bitsPerPixel: 0
            )
        )
        rep.size = view.bounds.size
        appearance.performAsCurrentDrawingAppearance {
            view.cacheDisplay(in: view.bounds, to: rep)
        }
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }
}

/// Reports a chosen backing scale, so views pick the bitmaps a display of that scale would.
private final class FixedScaleWindow: NSWindow {
    var fixedScale: CGFloat = 2
    override var backingScaleFactor: CGFloat { fixedScale }
}
