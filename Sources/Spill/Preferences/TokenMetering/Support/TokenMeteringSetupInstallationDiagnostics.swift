import Foundation

enum TokenMeteringSetupInstallationDiagnostics {
    static func isInstalled(for installedTools: Set<TokenUsageAITool>) -> Bool {
        guard !installedTools.isEmpty else {
            return false
        }

        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: TokenMeteringSetupInstaller.defaultInstallURL().path) else {
            return false
        }

        return installedTools.allSatisfy { tool in
            adapterConfigured(for: tool)
        }
    }

    private static func adapterConfigured(for tool: TokenUsageAITool) -> Bool {
        switch tool {
        case .codex:
            return TokenMeteringAdapterConnectionDiagnostics.status(
                for: TokenMeteringAdapterKit.codex
            ).isActive
        case .claude:
            return TokenMeteringAdapterConnectionDiagnostics.status(
                for: TokenMeteringAdapterKit.claudeCode
            ).isActive
        case .antigravity, .grok:
            // Native active importers: nothing to install beyond the app.
            return true
        case .openAI, .unknown:
            return false
        }
    }

    static func connectionStatus(
        for tool: TokenUsageAITool,
        runtimeInstalled: Bool
    ) -> TokenMeteringAdapterConnectionStatus {
        // Antigravity and Grok Build use native active importers with no hook.
        guard tool != .antigravity, tool != .grok else {
            return runtimeInstalled
                ? TokenMeteringAdapterConnectionStatus(scriptInstalled: true, hookConfigured: true)
                : .missing
        }
        guard let adapter = TokenMeteringAdapterKit.localRuntimeAdapters.first(where: {
            $0.aiTool == tool
        }) else {
            return .missing
        }
        return TokenMeteringAdapterConnectionDiagnostics.status(for: adapter)
    }
}
