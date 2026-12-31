import AppKit
import SwiftUI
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

    func testRenderLiveMenuBarKittensWhenRequested() throws {
        guard let outputPath = ProcessInfo.processInfo.environment["SPILL_SETTINGS_PREVIEW_DIR"] else {
            throw XCTSkip("Set SPILL_SETTINGS_PREVIEW_DIR to render live menu bar kitten previews")
        }
        let directory = URL(fileURLWithPath: outputPath)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        _ = NSApplication.shared

        let styles: [(label: String, style: MenuBarTriggerIconStyle)] = [
            ("K1 크림", .kittenCream),
            ("K2 치즈", .kittenCheese),
            ("K3 회색", .kittenGray),
            ("K4 삼색", .kittenCalico)
        ]

        let themes: [(filename: String, appearance: NSAppearance.Name, barFill: NSColor, pressed: Bool)] = [
            ("menubar-kittens-light.png", .aqua, NSColor(calibratedRed: 0.91, green: 0.93, blue: 0.95, alpha: 1), false),
            ("menubar-kittens-dark.png", .darkAqua, NSColor(calibratedRed: 0.16, green: 0.17, blue: 0.21, alpha: 1), false),
            ("menubar-kittens-pressed.png", .darkAqua, NSColor(calibratedRed: 0.16, green: 0.17, blue: 0.21, alpha: 1), true)
        ]

        for theme in themes {
            let png = try renderMenuBarComparisonSheet(
                styles: styles,
                appearanceName: theme.appearance,
                barFill: theme.barFill,
                pressed: theme.pressed
            )
            try png.write(to: directory.appendingPathComponent(theme.filename), options: .atomic)
            XCTAssertGreaterThan(png.count, 3_000)
        }
    }

    private func renderMenuBarComparisonSheet(
        styles: [(label: String, style: MenuBarTriggerIconStyle)],
        appearanceName: NSAppearance.Name,
        barFill: NSColor,
        pressed: Bool
    ) throws -> Data {
        let appearance = try XCTUnwrap(NSAppearance(named: appearanceName))
        let rowHeight: CGFloat = 32
        let padding: CGFloat = 14
        let sheetWidth: CGFloat = 520
        let sheetHeight = padding * 2 + rowHeight * CGFloat(styles.count)

        let container = NSView(frame: NSRect(x: 0, y: 0, width: sheetWidth, height: sheetHeight))
        let window = NSWindow(
            contentRect: container.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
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

        return try snapshotView(container, appearance: appearance)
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
            symbolName: triggerStyle.symbolName(isActive: false),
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

    private func snapshotView(_ view: NSView, appearance: NSAppearance) throws -> Data {
        let scale: CGFloat = 2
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
