import SwiftUI

struct WindowActionButton: View {
    let action: SpillAction
    let shortcutKey: WindowActionShortcutKey
    let appLanguage: SpillAppLanguage
    let perform: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: perform) {
            VStack(spacing: 2) {
                Spacer(minLength: 0)

                Image(systemName: action.symbolName ?? "macwindow")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 18, height: 15)

                Text(labelText)
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)

                if shortcutKey != .off {
                    Text(shortcutText)
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(Color.secondary)
                }

                Spacer(minLength: 0)
            }
            .foregroundStyle(foregroundColor)
            .frame(width: 76, height: 44)
            .background(
                backgroundColor,
                in: RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.tile, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.tile, style: .continuous)
                    .stroke(
                        SpillSurfaceStyle.Border.controlStroke(isHovered: isHovered),
                        lineWidth: SpillSurfaceStyle.Border.hairlineWidth
                    )
            }
            .shadow(
                color: SpillSurfaceStyle.Shadow.interactiveColor(isHovered: isHovered),
                radius: SpillSurfaceStyle.Shadow.interactiveRadius(isHovered: isHovered),
                y: SpillSurfaceStyle.Shadow.interactiveYOffset(isHovered: isHovered)
            )
            .contentShape(RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.tile, style: .continuous))
            .animation(SpillSurfaceStyle.Hover.animation, value: isHovered)
        }
        .buttonStyle(.plain)
        .disabled(!action.state.isEnabled)
        .opacity(action.state.isEnabled ? 1 : 0.7)
        .onHover { isHovered = $0 }
    }

    private var labelText: String {
        switch action.kind {
        case .window(.leftHalf):
            return AppL10n.windowActionTitle(.leftHalf, appLanguage: appLanguage)
        case .window(.rightHalf):
            return AppL10n.windowActionTitle(.rightHalf, appLanguage: appLanguage)
        case .window(.topHalf):
            return AppL10n.windowActionTitle(.topHalf, appLanguage: appLanguage)
        case .window(.bottomHalf):
            return AppL10n.windowActionTitle(.bottomHalf, appLanguage: appLanguage)
        case .window(.center):
            return AppL10n.windowActionTitle(.center, appLanguage: appLanguage)
        case .window(.maximize):
            return AppL10n.windowActionTitle(.maximize, appLanguage: appLanguage)
        case .window(.topLeft):
            return AppL10n.windowActionTitle(.topLeft, appLanguage: appLanguage)
        case .window(.topRight):
            return AppL10n.windowActionTitle(.topRight, appLanguage: appLanguage)
        case .window(.bottomLeft):
            return AppL10n.windowActionTitle(.bottomLeft, appLanguage: appLanguage)
        case .window(.bottomRight):
            return AppL10n.windowActionTitle(.bottomRight, appLanguage: appLanguage)
        case .window(.previousDisplay):
            return AppL10n.windowActionTitle(.previousDisplay, appLanguage: appLanguage)
        case .window(.nextDisplay):
            return AppL10n.windowActionTitle(.nextDisplay, appLanguage: appLanguage)
        case .window(.restore):
            return AppL10n.windowActionTitle(.restore, appLanguage: appLanguage)
        }
    }

    private var shortcutText: String {
        guard case let .window(kind) = action.kind else {
            return ""
        }

        return kind.shortcutLabel(for: shortcutKey)
    }

    private var foregroundColor: Color {
        action.state.isEnabled ? .primary : .secondary
    }

    private var backgroundColor: Color {
        SpillSurfaceStyle.Surface.interactiveControlFill(isHovered: isHovered)
    }

}
