import SwiftUI

extension TokenUsageAITool {
    var dashboardTint: Color {
        switch self {
        case .codex:
            return Color(nsColor: NSColor(name: nil) { appearance in
                if appearance.name.rawValue.lowercased().contains("dark") {
                    return NSColor(red: 0.18, green: 0.67, blue: 0.69, alpha: 1.0)
                } else {
                    return NSColor(red: 0.08, green: 0.55, blue: 0.57, alpha: 1.0)
                }
            })
        case .claude:
            return Color(nsColor: NSColor(name: nil) { appearance in
                if appearance.name.rawValue.lowercased().contains("dark") {
                    return NSColor(red: 0.80, green: 0.48, blue: 0.36, alpha: 1.0)
                } else {
                    return NSColor(red: 0.72, green: 0.38, blue: 0.26, alpha: 1.0)
                }
            })
        case .antigravity:
            return Color(nsColor: NSColor(name: nil) { appearance in
                if appearance.name.rawValue.lowercased().contains("dark") {
                    return NSColor(red: 0.25, green: 0.52, blue: 0.88, alpha: 1.0)
                } else {
                    return NSColor(red: 0.18, green: 0.42, blue: 0.76, alpha: 1.0)
                }
            })
        case .grok:
            return Color(nsColor: NSColor(name: nil) { appearance in
                if appearance.name.rawValue.lowercased().contains("dark") {
                    return NSColor(red: 0.62, green: 0.50, blue: 0.86, alpha: 1.0)
                } else {
                    return NSColor(red: 0.47, green: 0.36, blue: 0.72, alpha: 1.0)
                }
            })
        case .openAI:
            return Color(nsColor: NSColor(name: nil) { appearance in
                if appearance.name.rawValue.lowercased().contains("dark") {
                    return NSColor(red: 0.20, green: 0.58, blue: 0.45, alpha: 1.0)
                } else {
                    return NSColor(red: 0.12, green: 0.48, blue: 0.35, alpha: 1.0)
                }
            })
        case .unknown:
            return .secondary
        }
    }
}

extension LocalAIToolKind {
    var dashboardTint: Color {
        switch self {
        case .codex:
            return TokenUsageAITool.codex.dashboardTint
        case .claude:
            return TokenUsageAITool.claude.dashboardTint
        case .antigravity:
            return TokenUsageAITool.antigravity.dashboardTint
        case .grok:
            return TokenUsageAITool.grok.dashboardTint
        case .openAI:
            return TokenUsageAITool.openAI.dashboardTint
        }
    }
}
