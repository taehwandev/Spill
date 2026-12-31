import Foundation

/// Words for the headline number and the period it covers, so the title always
/// names the Work Item, tool, folder, and date behind the number below it.
enum TokenMeteringDashboardHeadline {
    static func title(
        sessionTitle: String?,
        tool: TokenUsageAITool?,
        folderTitle: String?,
        periodText: String,
        language: TokenMeteringLanguage
    ) -> String {
        var parts: [String] = []
        if let sessionTitle {
            parts.append(TokenMeteringL10n.text(.selectedWorkItemHeader, language: language))
            parts.append(sessionTitle)
        } else {
            parts.append(tool?.dashboardLabel(language: language)
                ?? TokenMeteringL10n.text(.allToolsCombined, language: language))
            if let folderTitle {
                parts.append(folderTitle)
            }
        }
        parts.append(periodText)
        return parts.joined(separator: " · ")
    }

    /// The short period name in the headline; a picked day or a navigated
    /// window names its dates instead, because "7 days" would mislead there.
    static func periodText(
        period: TokenUsageDashboardPeriod,
        offset: Int,
        selectedDayTitle: String?,
        language: TokenMeteringLanguage,
        now: Date = Date()
    ) -> String {
        if let selectedDayTitle {
            return selectedDayTitle
        }
        guard offset != 0 else {
            return period.title(language: language)
        }
        return windowText(period: period, offset: offset, selectedDayTitle: nil, language: language, now: now)
    }

    /// The dated window shown in the period bar.
    static func windowText(
        period: TokenUsageDashboardPeriod,
        offset: Int,
        selectedDayTitle: String?,
        language: TokenMeteringLanguage,
        now: Date = Date()
    ) -> String {
        if let selectedDayTitle {
            return selectedDayTitle
        }

        let formatter = TokenUsageDashboardSnapshot.cachedDateFormatter(
            dateStyle: .medium,
            timeStyle: .none,
            locale: .current,
            timeZone: .current
        )
        let calendar = Calendar.current

        switch period {
        case .today:
            let date = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) ?? now
            return formatter.string(from: date)
        case .sevenDays, .thirtyDays:
            let dayCount = period == .sevenDays ? 7 : 30
            let base = TokenUsageDashboardSnapshot.periodStartDate(dayCount: dayCount, now: now, calendar: calendar)
            if let start = calendar.date(byAdding: .day, value: offset * dayCount, to: base),
               let end = calendar.date(byAdding: .day, value: dayCount - 1, to: start) {
                return "\(formatter.string(from: start)) – \(formatter.string(from: end))"
            }
            return TokenMeteringL10n.text(
                period == .sevenDays ? .periodSevenDays : .periodThirtyDays,
                language: language
            )
        case .all:
            return offset == 0
                ? TokenMeteringL10n.text(.periodAllHistory, language: language)
                : "\(calendar.component(.year, from: now) + offset)"
        }
    }
}
