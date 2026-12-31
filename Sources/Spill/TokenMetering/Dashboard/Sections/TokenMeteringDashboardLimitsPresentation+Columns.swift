import SwiftUI

/// Wording for the limit columns on an AI tool card: a spelled-out window
/// name, the remaining value with "left", and an absolute reset moment. Kept
/// beside the chip rules it builds on, but in its own file so the card's
/// column vocabulary has one owner.
extension TokenMeteringDashboardLimitsPresentation {
    /// The spelled-out column title: "5-hour", "Weekly", "Fable Weekly".
    /// Card columns have room for words, and "5h"/"Wk" were the part readers
    /// had to decode.
    func columnTitle(for gauge: TokenUsageLimitSnapshot) -> String {
        guard let windowName = Self.windowName(windowMinutes: gauge.windowMinutes, language: language) else {
            return gauge.label
        }
        guard gauge.aiTool != .antigravity, gauge.isScopedVariant else {
            return windowName
        }
        var scopeLabel = gauge.label
        for suffix in [" Weekly", " 5-hour"] where scopeLabel.hasSuffix(suffix) {
            scopeLabel.removeLast(suffix.count)
        }
        return "\(scopeLabel) \(windowName)"
    }

    /// The name every surface of one tool card uses for a limit. It is the
    /// column title unless another limit of the same tool would read the same;
    /// then the name the data already carries is added. A limit whose label
    /// only names its window has nothing to add and keeps the shared title.
    func limitName(for gauge: TokenUsageLimitSnapshot, in group: ToolGroup) -> String {
        let title = columnTitle(for: gauge)
        let isShared = group.snapshots.contains {
            $0.limitKey != gauge.limitKey && columnTitle(for: $0) == title
        }
        guard isShared, let scope = Self.scopeName(for: gauge) else {
            return title
        }
        return "\(scope) \(title)"
    }

    private static func scopeName(for gauge: TokenUsageLimitSnapshot) -> String? {
        var name = gauge.label
        for suffix in [" Weekly", " 5-hour"] where name.hasSuffix(suffix) {
            name.removeLast(suffix.count)
        }
        // "Weekly", "5-hour", "3-day", "90m": window words, not identities.
        let isWindowWord = name == "Weekly"
            || name.range(of: #"^\d+(-(day|hour|minute)|m)$"#, options: .regularExpression) != nil
        return isWindowWord || name.isEmpty ? nil : name
    }

    static func windowName(windowMinutes: Int?, language: TokenMeteringLanguage) -> String? {
        guard let minutes = windowMinutes, minutes > 0 else {
            return nil
        }
        if minutes == 10_080 {
            return TokenMeteringL10n.text(.limitsWindowWeekly, language: language)
        }
        let count: Int
        let unit: TokenMeteringLimitWindowUnit
        if minutes % 10_080 == 0 {
            count = minutes / 10_080
            unit = .weeks
        } else if minutes % 1_440 == 0 {
            count = minutes / 1_440
            unit = .days
        } else if minutes % 60 == 0 {
            count = minutes / 60
            unit = .hours
        } else {
            count = minutes
            unit = .minutes
        }
        return TokenMeteringL10n.limitsWindowName(count: count, unit: unit, language: language)
    }

    /// "87% left" for window limits, the balance for credits, "—" when the
    /// window closed unread. Saying "left" is what separates this number
    /// from the tool's share of total usage on the same card.
    func columnValue(for gauge: TokenUsageLimitSnapshot) -> String {
        guard let remaining = gauge.remainingPercent else {
            return headlineValue(for: gauge)
        }
        let prefix = gauge.source == .estimated ? "~" : ""
        return TokenMeteringL10n.limitsPercentLeft(prefix + formattedPercent(remaining), language: language)
    }

    /// Absolute reset moment for a column: "14:30" today, "Fri 09:00" within
    /// the week, "12/24" beyond. Absolute because nothing re-renders the card
    /// on a clock, so a relative "in 2h" would silently go stale.
    func columnReset(for gauge: TokenUsageLimitSnapshot, now: Date = Date()) -> String? {
        guard let resetsAt = gauge.resetsAt, resetsAt > now else {
            return nil
        }
        if Calendar.autoupdatingCurrent.isDate(resetsAt, inSameDayAs: now) {
            return TokenUsageLimitSnapshot.shortTimeFormatter.string(from: resetsAt)
        }
        if resetsAt.timeIntervalSince(now) < 6 * 24 * 3_600 {
            return TokenUsageLimitSnapshot.weekdayTimeFormatter.string(from: resetsAt)
        }
        return TokenUsageLimitSnapshot.shortDayFormatter.string(from: resetsAt)
    }

    /// Threshold color for a remaining value; nil keeps the default color.
    /// Same thresholds as the ring: warning at 20% left, critical at 5%.
    static func remainingSeverityColor(for gauge: TokenUsageLimitSnapshot) -> Color? {
        guard let remaining = gauge.remainingPercent, !gauge.isExpiredReading else {
            return nil
        }
        if remaining <= 5 {
            return .red
        }
        if remaining <= 20 {
            return .orange
        }
        return nil
    }

}

extension TokenUsageLimitSnapshot {
    /// "Fri 09:00" — column reset stamp for a reset later this week.
    static let weekdayTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.setLocalizedDateFormatFromTemplate("EEE HH:mm")
        return formatter
    }()
}
