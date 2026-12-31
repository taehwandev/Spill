import SwiftUI

/// Visible items shown next to the macOS clock: Caffeine, CPU, Memory, Network, and AI.
@MainActor
struct ClockAreaStatusPreferencesSection: View {
    @ObservedObject var settings: SpillSettings

    func t(_ key: PreferencesTextKey) -> String {
        PreferencesL10n.text(key, appLanguage: settings.appLanguage)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(t(.clockAreaStatusDetail))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 10) {
                ForEach(clockAreaItems) { item in
                    if SpillMenuBarStatusItem.graphPresentationSupported.contains(item) {
                        metricPresentationPicker(for: item)
                    } else {
                        HStack {
                            Label(menuBarStatusTitle(for: item), systemImage: item.symbolName)
                                .font(.callout)
                            Spacer()
                            Toggle(menuBarStatusTitle(for: item), isOn: menuBarStatusBinding(for: item))
                                .labelsHidden()
                                .toggleStyle(.switch)
                        }
                    }
                }
            }

            if settings.isMenuBarStatusItemEnabled(.ai) {
                Divider()
                    .background(Color.primary.opacity(0.06))

                HStack(spacing: 10) {
                    Label(t(.clockAreaTokenDisplay), systemImage: "number.circle")
                        .font(.callout)

                    Spacer()

                    Picker(t(.clockAreaTokenDisplay), selection: $settings.menuBarTokenDisplayMode) {
                        ForEach(MenuBarTokenDisplayMode.allCases) { mode in
                            Text(mode.title(appLanguage: settings.appLanguage)).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 170, alignment: .trailing)
                }
            }
        }
    }

    var clockAreaItems: [SpillMenuBarStatusItem] {
        [.caffeine, .cpu, .memory, .network, .ai]
    }

    func menuBarStatusBinding(for item: SpillMenuBarStatusItem) -> Binding<Bool> {
        Binding {
            settings.isMenuBarStatusItemEnabled(item)
        } set: { enabled in
            settings.setMenuBarStatusItem(item, enabled: enabled)
        }
    }

    func metricPresentationBinding(
        for item: SpillMenuBarStatusItem
    ) -> Binding<MenuBarMetricPresentationMode> {
        Binding {
            settings.menuBarMetricPresentationMode(for: item)
        } set: { mode in
            settings.setMenuBarMetricPresentationMode(mode, for: item)
        }
    }

    func metricPresentationPicker(for item: SpillMenuBarStatusItem) -> some View {
        MenuBarOptionPickerRow(
            title: menuBarStatusTitle(for: item),
            symbolName: item.symbolName,
            selection: metricPresentationBinding(for: item)
        ) {
            ForEach(MenuBarMetricPresentationMode.allCases) { mode in
                Text(mode.title(appLanguage: settings.appLanguage)).tag(mode)
            }
        }
    }
}
