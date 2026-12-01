import Foundation

extension LocalAIToolKind {
    var tokenUsageDashboardTool: TokenUsageAITool? {
        switch self {
        case .codex:
            return .codex
        case .claude:
            return .claude
        case .antigravity:
            return .antigravity
        case .grok:
            return .grok
        case .openAI:
            return nil
        }
    }

    var isTokenDashboardAgentTool: Bool {
        switch self {
        case .codex, .claude, .antigravity, .grok:
            return true
        case .openAI:
            return false
        }
    }
}

extension TokenUsageAITool {
    var localAIToolKind: LocalAIToolKind? {
        switch self {
        case .codex:
            return .codex
        case .claude:
            return .claude
        case .antigravity:
            return .antigravity
        case .grok:
            return .grok
        case .unknown, .openAI:
            return nil
        }
    }
}
