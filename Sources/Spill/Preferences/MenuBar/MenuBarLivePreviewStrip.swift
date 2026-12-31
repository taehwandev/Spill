import AppKit
import SwiftUI

/// Single unified realistic macOS menu bar preview shown at the top of the Menu Bar
/// Preferences tab. Uses real menu bar colors (black/white for monochrome glyphs, full color
/// for K1-K4 kittens and the brand droplet) and real animation timing.
@MainActor
struct MenuBarLivePreviewStrip: View {
    @ObservedObject var settings: SpillSettings
    let language: SpillAppLanguage

    @State private var animationStartDate = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(
                    PreferencesL10n.text(.menuBarPreviewTitle, appLanguage: language),
                    systemImage: "menubar.rectangle"
                )
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

                Spacer()

                Text(previewModeTitle)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            menuBarStrip
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(NSColor.controlBackgroundColor).opacity(0.65))
        )
        .shadow(color: Color.black.opacity(0.04), radius: 8, x: 0, y: 4)
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.primary.opacity(0.09), lineWidth: 0.5)
        }
        .onChange(of: settings.menuBarTriggerIconStyle) { _, _ in
            animationStartDate = Date()
        }
        .onChange(of: settings.useSpillAnimation) { _, _ in
            animationStartDate = Date()
        }
    }

    private var menuBarStrip: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)

            spillPreviewItems

            Divider()
                .frame(height: 12)
                .opacity(0.35)

            systemClockAnchor
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.primary.opacity(0.09), lineWidth: 0.75)
        )
    }

    @ViewBuilder
    private var spillPreviewItems: some View {
        if settings.menuBarStatusSplitGroups {
            HStack(spacing: 10) {
                mainGroupChips
                if !systemPreviewItems.isEmpty {
                    HStack(spacing: chipSpacing) {
                        ForEach(systemPreviewItems) { item in
                            metricPreviewChip(for: item)
                        }
                    }
                }
                if settings.isMenuBarStatusItemEnabled(.ai) {
                    metricPreviewChip(for: .ai)
                }
            }
        } else {
            HStack(spacing: chipSpacing) {
                mainGroupChips
                ForEach(previewItems) { item in
                    metricPreviewChip(for: item)
                }
            }
        }
    }

    private var mainGroupChips: some View {
        HStack(spacing: chipSpacing) {
            if settings.isMenuBarStatusItemEnabled(.caffeine) {
                Image(systemName: SpillMenuBarStatusItem.caffeine.symbolName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.primary.opacity(0.88))
                    .frame(width: 16, height: 18)
            }
            animatedTriggerIcon
        }
    }

    @ViewBuilder
    private var animatedTriggerIcon: some View {
        let style = settings.menuBarTriggerIconStyle
        let isAnimated = settings.useSpillAnimation && style.animates
        if isAnimated {
            TimelineView(.animation(minimumInterval: MenuBarTriggerPreviewClock.frameInterval)) { context in
                let elapsed = context.date.timeIntervalSince(animationStartDate)
                let phase = MenuBarTriggerPreviewClock.phase(
                    for: style,
                    elapsed: elapsed,
                    isAnimated: true
                )
                triggerIconImage(style: style, phase: phase)
            }
        } else {
            triggerIconImage(style: style, phase: 0)
        }
    }

    private func triggerIconImage(style: MenuBarTriggerIconStyle, phase: CGFloat) -> some View {
        let iconSize = style.iconSize(forHeight: 18)
        return Group {
            if let image = MenuBarTriggerIconRenderer.image(
                style: style,
                phase: phase,
                size: 18
            ) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .antialiased(true)
                    .frame(width: iconSize.width, height: iconSize.height)
                    .foregroundStyle(Color.primary)
            } else {
                Image(systemName: style.symbolName(isActive: false))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.primary)
            }
        }
        .accessibilityHidden(true)
    }

    private var systemClockAnchor: some View {
        HStack(spacing: 6) {
            Image(systemName: "wifi")
                .font(.system(size: 11, weight: .medium))
            Text("9:41")
                .font(.system(size: 12, weight: .medium).monospacedDigit())
        }
        .foregroundStyle(Color.primary.opacity(0.42))
        .accessibilityHidden(true)
    }

    private var chipSpacing: CGFloat {
        settings.menuBarStatusCompactMode ? 4 : 6
    }

    private var systemPreviewItems: [SpillMenuBarStatusItem] {
        previewItems.filter { $0 == .cpu || $0 == .memory || $0 == .network }
    }
}
