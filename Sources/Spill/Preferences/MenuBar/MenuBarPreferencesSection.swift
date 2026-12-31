import SwiftUI

struct MenuBarPreferencesSection: View {
    @ObservedObject var settings: SpillSettings
    let language: SpillAppLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            MenuBarLivePreviewStrip(
                settings: settings,
                language: language
            )

            PreferenceCard(title: t(.menuBarIconAnimation), symbolName: "paintpalette.fill", iconColor: .pink) {
                VStack(alignment: .leading, spacing: 12) {
                    MenuBarTriggerIconGallery(
                        selection: $settings.menuBarTriggerIconStyle,
                        isAnimated: settings.useSpillAnimation,
                        language: language
                    )

                    Text(settings.menuBarTriggerIconStyle.subtitle(appLanguage: language))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)

                    Divider()
                        .background(Color.primary.opacity(0.06))

                    HStack(alignment: .center, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t(.useSpillAnimation))
                                .font(.callout.weight(.medium))
                                .foregroundStyle(.primary)
                            Text(t(.useSpillAnimationDetail))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Spacer(minLength: 8)

                        Toggle(t(.useSpillAnimation), isOn: $settings.useSpillAnimation)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                }
            }

            PreferenceCard(title: t(.clockAreaStatus), symbolName: "menubar.rectangle", iconColor: .teal) {
                ClockAreaStatusPreferencesSection(settings: settings)
            }

            PreferenceCard(title: t(.clockAreaLayoutAndStyle), symbolName: "slider.horizontal.3", iconColor: .blue) {
                ClockAreaLayoutPreferencesSection(settings: settings)
            }
        }
    }

    private func t(_ key: PreferencesTextKey) -> String {
        PreferencesL10n.text(key, appLanguage: language)
    }
}
