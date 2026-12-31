import SwiftUI

struct PowerPreferencesSection: View {
    @ObservedObject var settings: SpillSettings

    private func t(_ key: PreferencesTextKey) -> String {
        PreferencesL10n.text(key, appLanguage: settings.appLanguage)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Text(t(.defaultDuration))
                    .font(.system(size: 13, weight: .medium))

                Spacer(minLength: 8)

                Picker(t(.defaultDuration), selection: $settings.sleepGuardDefaultDuration) {
                    ForEach(settings.availableSleepGuardDurations) { duration in
                        Text(AppL10n.sleepDurationTitle(duration, appLanguage: settings.appLanguage))
                            .tag(duration)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
            }

            switchRow(t(.keepDisplayAwakeDuringCaffeine), isOn: $settings.sleepGuardKeepsDisplayAwake)

            switchRow(t(.showRemainingTimeInClockArea), isOn: $settings.sleepGuardShowsRemainingInMenuBar)

            switchRow(t(.warningShowNeverDuration), isOn: $settings.sleepGuardAllowsIndefinite)

            if settings.sleepGuardAllowsIndefinite {
                Text(t(.neverCaffeineWarning))
                    .font(.footnote)
                    .foregroundStyle(.orange)
            }
        }
    }

    private func switchRow(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Text(title)
                .font(.system(size: 13, weight: .medium))

            Spacer(minLength: 8)

            Toggle(title, isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }
}
