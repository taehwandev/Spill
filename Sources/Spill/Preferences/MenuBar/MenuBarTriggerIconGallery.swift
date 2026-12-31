import AppKit
import SwiftUI

/// Visual 4x2 card gallery for selecting the menu bar trigger icon.
/// Only the selected or hovered card animates (when Spill animation is enabled);
/// keyboard arrows and VoiceOver traits are supported across all eight options.
@MainActor
struct MenuBarTriggerIconGallery: View {
    private static let columnCount = 4

    @Binding var selection: MenuBarTriggerIconStyle
    let isAnimated: Bool
    let language: SpillAppLanguage

    @State private var hoveredStyle: MenuBarTriggerIconStyle?
    @FocusState private var focusedStyle: MenuBarTriggerIconStyle?

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 10),
        count: columnCount
    )

    var body: some View {
        let styles = MenuBarTriggerIconStyle.selectableCases
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(Array(styles.enumerated()), id: \.element.id) { index, style in
                MenuBarTriggerIconCard(
                    style: style,
                    isSelected: selection == style,
                    isHovered: hoveredStyle == style,
                    isFocused: focusedStyle == style,
                    isAnimated: isAnimated,
                    language: language,
                    onSelect: {
                        selection = style
                        focusedStyle = style
                    },
                    onHoverChanged: { hovering in
                        if hovering {
                            hoveredStyle = style
                        } else if hoveredStyle == style {
                            hoveredStyle = nil
                        }
                    }
                )
                .focused($focusedStyle, equals: style)
                .onKeyPress(.leftArrow) {
                    moveSelection(from: index, delta: -1, in: styles)
                }
                .onKeyPress(.rightArrow) {
                    moveSelection(from: index, delta: 1, in: styles)
                }
                .onKeyPress(.upArrow) {
                    moveSelection(from: index, delta: -Self.columnCount, in: styles)
                }
                .onKeyPress(.downArrow) {
                    moveSelection(from: index, delta: Self.columnCount, in: styles)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(PreferencesL10n.text(.menuBarTriggerIcon, appLanguage: language))
    }

    private func moveSelection(
        from index: Int,
        delta: Int,
        in styles: [MenuBarTriggerIconStyle]
    ) -> KeyPress.Result {
        let target = index + delta
        guard styles.indices.contains(target) else {
            return .ignored
        }
        let nextStyle = styles[target]
        selection = nextStyle
        focusedStyle = nextStyle
        return .handled
    }
}

@MainActor
private struct MenuBarTriggerIconCard: View {
    private static let artworkSlotHeight: CGFloat = 36
    private static let classicIconHeight: CGFloat = 26

    let style: MenuBarTriggerIconStyle
    let isSelected: Bool
    let isHovered: Bool
    let isFocused: Bool
    let isAnimated: Bool
    let language: SpillAppLanguage
    let onSelect: () -> Void
    let onHoverChanged: (Bool) -> Void

    @State private var animationStartDate: Date?

    private var shouldAnimateCard: Bool {
        isAnimated && style.animates && (isSelected || isHovered)
    }

    var body: some View {
        Button(action: onSelect) {
            VStack(spacing: 6) {
                artworkView
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.artworkSlotHeight)

                Text(style.title(appLanguage: language))
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.86))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(cardBackground)
            .overlay(cardBorder)
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .padding(6)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover(perform: onHoverChanged)
        .onChange(of: shouldAnimateCard) { _, active in
            animationStartDate = active ? Date() : nil
        }
        .onAppear {
            if shouldAnimateCard, animationStartDate == nil {
                animationStartDate = Date()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(style.title(appLanguage: language))
        .accessibilityValue(
            isSelected ? PreferencesL10n.text(.triggerIconSelected, appLanguage: language) : ""
        )
        .accessibilityHint(style.subtitle(appLanguage: language))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
    }

    @ViewBuilder
    private var artworkView: some View {
        if shouldAnimateCard {
            TimelineView(.animation(minimumInterval: MenuBarTriggerPreviewClock.frameInterval)) { context in
                let elapsed = context.date.timeIntervalSince(animationStartDate ?? context.date)
                let phase = MenuBarTriggerPreviewClock.phase(
                    for: style,
                    elapsed: elapsed,
                    isAnimated: true
                )
                iconImage(phase: phase)
            }
        } else {
            iconImage(phase: 0)
        }
    }

    @ViewBuilder
    private func iconImage(phase: CGFloat) -> some View {
        let renderHeight = style.isColorKitten ? Self.artworkSlotHeight : Self.classicIconHeight
        let displaySize = style.iconSize(forHeight: renderHeight)
        if let image = MenuBarTriggerIconRenderer.image(
            style: style,
            phase: phase,
            size: renderHeight
        ) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .antialiased(true)
                .frame(width: displaySize.width, height: displaySize.height)
                .foregroundStyle(Color.primary)
        } else {
            Image(systemName: style.symbolName(isActive: false))
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Color.primary)
        }
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(
                isSelected
                    ? Color.accentColor.opacity(0.11)
                    : Color.primary.opacity(isHovered ? 0.06 : 0.03)
            )
    }

    private var cardBorder: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(
                isSelected
                    ? Color.accentColor
                    : (isFocused ? Color.accentColor.opacity(0.75) : Color.primary.opacity(isHovered ? 0.16 : 0.08)),
                lineWidth: isSelected || isFocused ? 1.5 : 0.75
            )
    }
}
