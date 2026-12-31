import SwiftUI

/// Layout, compact/split behavior, typography, and highlight threshold for clock-area status.
@MainActor
struct ClockAreaLayoutPreferencesSection: View {
    @ObservedObject var settings: SpillSettings

    func t(_ key: PreferencesTextKey) -> String {
        PreferencesL10n.text(key, appLanguage: settings.appLanguage)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            MenuBarOptionPickerRow(
                title: t(.layout),
                symbolName: "rectangle.split.1x2",
                selection: $settings.menuBarStatusLayoutStyle
            ) {
                ForEach(MenuBarStatusLayoutStyle.allCases) { style in
                    Text(style.title(appLanguage: settings.appLanguage)).tag(style)
                }
            }

            MenuBarModeToggleRow(
                title: t(.clockAreaCompactMode),
                detail: t(.clockAreaCompactModeDetail),
                systemImage: "rectangle.compress.vertical",
                isOn: $settings.menuBarStatusCompactMode
            )

            MenuBarModeToggleRow(
                title: t(.clockAreaSplitGroups),
                detail: t(.clockAreaSplitGroupsDetail),
                systemImage: "rectangle.split.3x1",
                isOn: $settings.menuBarStatusSplitGroups
            )

            Divider()
                .background(Color.primary.opacity(0.06))

            if settings.hasTextPresentedMenuBarStatusItems {
                HStack {
                    Label(t(.clockAreaTextBold), systemImage: "bold")
                        .font(.callout)
                    Spacer()
                    Toggle(t(.clockAreaTextBold), isOn: $settings.menuBarStatusTextBold)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Label(t(.clockAreaTextSize), systemImage: "textformat.size")
                            .font(.callout)
                        Spacer()
                        Text(String(format: "%.1fpt", settings.menuBarStatusFontSize))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: $settings.menuBarStatusFontSize,
                        in: 10...15,
                        step: 0.5
                    )
                }

                MenuBarOptionPickerRow(
                    title: t(.decimals),
                    symbolName: "percent",
                    selection: $settings.menuBarStatusPrecision
                ) {
                    ForEach(MenuBarStatusPrecision.allCases) { precision in
                        Text(precision.title).tag(precision)
                    }
                }
            }

            MenuBarOptionPickerRow(
                title: t(.highlight),
                symbolName: "gauge.with.dots.needle.67percent",
                selection: $settings.menuBarStatusHighlightThreshold
            ) {
                ForEach(MenuBarStatusHighlightThreshold.allCases) { threshold in
                    Text(threshold.title).tag(threshold)
                }
            }
        }
    }
}
