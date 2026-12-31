import AppKit
import SwiftUI

struct TokenMeteringDashboardSetupPanel: View {
    @ObservedObject var aiStatusStore: AIStatusStore
    /// Refreshed by the sidebar when the dashboard opens and when detected
    /// tools change, so opening this panel reads nothing again.
    @ObservedObject var setupActionStore: TokenMeteringSetupActionStore = .shared
    let language: TokenMeteringLanguage
    @State private var isSetupPromptCopied = false

    var body: some View {
        TokenMeteringDashboardRailPanel(
            title: TokenMeteringSetupL10n.text(.setupDashboardTitle, language: language)
        ) {
            VStack(alignment: .leading, spacing: 9) {
                Text(TokenMeteringSetupL10n.text(setupActionStore.statusTextKey, language: language))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                TokenMeteringSetupActionControls(
                    store: setupActionStore,
                    installedTools: installedTokenTools,
                    language: language,
                    isSetupPromptCopied: isSetupPromptCopied,
                    copySetupPromptAction: copySetupPrompt
                )
            }
        }
    }

    private var installedTokenTools: Set<TokenUsageAITool> {
        TokenMeteringToolAvailability.installedTools(from: aiStatusStore.detectedStatuses)
    }

    private func copySetupPrompt() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(TokenMeteringGlobalSetup.workflowPrompt, forType: .string)
        isSetupPromptCopied = true

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            isSetupPromptCopied = false
        }
    }
}
