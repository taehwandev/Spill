import SwiftUI

struct AutomaticUpdatePreferencesView: View {
    @ObservedObject var updater: SparkleUpdateController
    let language: SpillAppLanguage

    private func t(_ key: PreferencesTextKey) -> String {
        PreferencesL10n.text(key, appLanguage: language)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Swift 6.2/6.3 release IRGen crashes on the actor-isolated method references here.
            HStack(alignment: .center, spacing: 12) {
                Text(t(.automaticUpdateChecks))
                    .font(.system(size: 13, weight: .medium))

                Spacer(minLength: 8)

                Toggle(t(.automaticUpdateChecks), isOn: Binding(
                    get: { updater.automaticChecks },
                    set: { isEnabled in updater.setAutomaticChecks(isEnabled) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }

            HStack(alignment: .center, spacing: 12) {
                Text(t(.automaticUpdateInstall))
                    .font(.system(size: 13, weight: .medium))

                Spacer(minLength: 8)

                Toggle(t(.automaticUpdateInstall), isOn: Binding(
                    get: { updater.automaticDownloads },
                    set: { isEnabled in updater.setAutomaticDownloads(isEnabled) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }
            .disabled(!updater.allowsAutomaticDownloads)

            Text(t(.automaticUpdateDetail))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension PreferencesTextKey {
    static let automaticUpdateChecks = Self(rawValue: "automaticUpdateChecks")
    static let automaticUpdateInstall = Self(rawValue: "automaticUpdateInstall")
    static let automaticUpdateDetail = Self(rawValue: "automaticUpdateDetail")
}
