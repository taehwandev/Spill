import SwiftUI

// Shared segmented-picker row and localized status titles for Menu Bar Preferences controls.

struct MenuBarOptionPickerRow<Value: Hashable, Content: View>: View {
    let title: String
    let symbolName: String
    @Binding var selection: Value
    let content: Content

    init(
        title: String,
        symbolName: String,
        selection: Binding<Value>,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.symbolName = symbolName
        self._selection = selection
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 10) {
            Label(title, systemImage: symbolName)
                .font(.callout)

            Spacer()

            Picker(title, selection: $selection) {
                content
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(maxWidth: 210, alignment: .trailing)
        }
    }
}

extension ClockAreaStatusPreferencesSection {
    func menuBarStatusTitle(for item: SpillMenuBarStatusItem) -> String {
        switch item {
        case .cpu:
            return "CPU"
        case .memory:
            return AppL10n.statusModuleTitle(.memory, appLanguage: settings.appLanguage)
        case .caffeine:
            return AppL10n.text(.caffeine, appLanguage: settings.appLanguage)
        case .gpu:
            return "GPU"
        case .network:
            return AppL10n.statusModuleTitle(.network, appLanguage: settings.appLanguage)
        case .ai:
            return "AI"
        }
    }
}
