import SwiftUI

// The file keeps its historical name; the separate Limits strip it once drew
// is gone, and the rules it owned now serve the AI tool tabs.

/// Limit reading rules for the dashboard: which tools hold a limit slot, which
/// gauges a tool shows, and how each reading is labeled. The AI tool tabs draw
/// these readings inline, so limits stay pinned beside the tool they belong
/// to instead of repeating the tool list in a separate strip.
///
/// Nothing here adds a refresh clock: file captures and AGY's native status
/// command share the existing collector. A reading is therefore always an
/// "as of" value, and says so once it stops being recent. Age and dimming
/// apply to each gauge independently so an old model pool cannot make a
/// fresh account-wide limit look stale.
struct TokenMeteringDashboardLimitsPresentation {
    let snapshots: [TokenUsageLimitSnapshot]
    /// Every tool the user has not hidden. Codex and Claude keep a limit slot
    /// even with no reading, because a slot that comes and goes is harder to
    /// read than one that is simply blank until its tool reports again.
    var tools: Set<TokenUsageAITool> = []
    let language: TokenMeteringLanguage

    private static let toolOrder: [TokenUsageAITool] = [.codex, .claude, .antigravity]

    /// Tools that hold a blank slot while waiting for a reading, because a
    /// reading can still arrive for them. AGY needs a supported, signed-in
    /// native status CLI, so it appears only after an actual reading arrives.
    private static let placeholderTools: Set<TokenUsageAITool> = [.codex, .claude]

    func group(for tool: TokenUsageAITool) -> ToolGroup? {
        toolGroups.first { $0.tool == tool }
    }
}

/// Chip grouping, kept internal so the rule that every visible tool holds a
/// chip can be verified directly rather than through a rendered view.
extension TokenMeteringDashboardLimitsPresentation {
    struct ToolGroup {
        let tool: TokenUsageAITool
        let snapshots: [TokenUsageLimitSnapshot]
        let gauges: [TokenUsageLimitSnapshot]
        let extraCount: Int
    }

    /// Why a chip has no value to show. A limit that was read once and whose
    /// window has since closed unread is a different state from one that was
    /// never read at all, and the difference is what the reader needs: the
    /// first says the number went out of date, the second that none arrived.
    static func emptyReason(for group: ToolGroup) -> TokenMeteringTextKey {
        group.snapshots.contains { $0.isExpiredReading }
            ? .limitsWindowClosedUnread
            : .limitsNoReading
    }

    /// How many limit columns a tool card spells out. Three covers a session
    /// window, the weekly window, and one model-scoped weekly side by side;
    /// anything past that stays in the detail popover.
    static let slotCount = 3
    /// Below this, "as of" is noise; above it, the reading's age is part of
    /// what the number means.
    static let staleThreshold: TimeInterval = 30 * 60

    /// Age and visual freshness belong to a limit, not its whole tool chip:
    /// Codex can have a current account-wide week beside an old model pool.
    static func ageLabel(
        for gauge: TokenUsageLimitSnapshot,
        at now: Date,
        language: TokenMeteringLanguage
    ) -> String? {
        let age = gauge.age(at: now)
        guard age > staleThreshold else { return nil }
        return TokenMeteringL10n.limitsAge(compactDuration(age), language: language)
    }

    static func outlivesWindow(_ gauge: TokenUsageLimitSnapshot, at now: Date) -> Bool {
        guard let window = gauge.windowDuration else { return false }
        return gauge.age(at: now) > window
    }

    var toolGroups: [ToolGroup] {
        let displaySnapshots = snapshots.filter {
            $0.aiTool != .antigravity || $0.limitKey.hasPrefix("agy_quota:gemini:")
        }
        // Tools that get a blank placeholder, plus every tool that actually
        // has a reading. The second half is what lets a tool with no
        // placeholder still appear once its data exists.
        let visible = tools.intersection(Self.placeholderTools)
            .union(displaySnapshots.map(\.aiTool))
        return Self.toolOrder.filter(visible.contains).map { tool in
            let toolSnapshots = displaySnapshots.filter { $0.aiTool == tool }
            var gauges = Self.slotGauges(in: toolSnapshots)
            if gauges.isEmpty,
               let fallback = toolSnapshots.first(where: { $0.remainingCredits != nil })
                   ?? TokenUsageLimitSnapshotStore.mostConstrained(in: toolSnapshots) {
                gauges = [fallback]
            }
            return ToolGroup(
                tool: tool,
                snapshots: toolSnapshots,
                gauges: gauges,
                extraCount: max(0, toolSnapshots.count - gauges.count)
            )
        }
    }

}

// MARK: - Accessibility

extension TokenMeteringDashboardLimitsPresentation {
    func accessibilityText(for group: ToolGroup) -> String {
        guard !group.gauges.isEmpty else {
            return "\(group.tool.dashboardLabel(language: language)) "
                + TokenMeteringL10n.text(Self.emptyReason(for: group), language: language)
        }
        let now = Date()
        let gauges = group.gauges
            .map { gauge in
                let remaining = gauge.remainingPercent.map {
                    TokenMeteringL10n.limitsPercentLeft(formattedPercent($0), language: language)
                } ?? headlineValue(for: gauge)
                var value = "\(limitName(for: gauge, in: group)) \(remaining)"
                if let reset = gauge.resetsAt {
                    value += ", " + TokenMeteringL10n.limitsResetsAt(resetStamp(for: reset), language: language)
                }
                guard let age = Self.ageLabel(for: gauge, at: now, language: language) else {
                    return value
                }
                return "\(value) \(age)"
            }
            .joined(separator: ", ")
        return "\(group.tool.dashboardLabel(language: language)) \(gauges)"
    }
}

// MARK: - Slot selection and formatting

/// Pure slot and label rules, kept out of the view body so they can be
/// verified directly: which gauges a chip shows is now a function of the
/// windows present in the data, not of a hardcoded pair.
extension TokenMeteringDashboardLimitsPresentation {
    /// One gauge per window length the tool actually reports, shortest window
    /// first, capped at the chip's slot count.
    ///
    /// The slots used to be the fixed pair five-hour-then-weekly, which fought
    /// the data: a Codex plan whose only window is weekly sends no five-hour
    /// limit at all, and a plan change rewrites which windows exist. Reading
    /// the slots off `windowMinutes` means a new or renamed window appears
    /// without a release, and a window the account does not have simply is not
    /// drawn.
    static func slotGauges(in toolSnapshots: [TokenUsageLimitSnapshot]) -> [TokenUsageLimitSnapshot] {
        let windowed = toolSnapshots
            .filter { $0.remainingPercent != nil && $0.windowMinutes != nil }
            .sorted { $0.limitKey < $1.limitKey }
        let byWindow = Dictionary(grouping: windowed) { $0.windowMinutes ?? 0 }
        var picked = byWindow.keys.sorted()
            .prefix(slotCount)
            .compactMap { representative(of: byWindow[$0] ?? []) }
        // Slots a distinct window leaves free go to limits that share a
        // window (a model-scoped weekly beside the general weekly), tightest
        // first, so the card shows them instead of hiding them behind a count.
        let pickedKeys = Set(picked.map(\.limitKey))
        let extras = windowed
            .filter { !pickedKeys.contains($0.limitKey) }
            .sorted { ($0.remainingPercent ?? 100, $0.limitKey) < ($1.remainingPercent ?? 100, $1.limitKey) }
        picked.append(contentsOf: extras.prefix(max(0, slotCount - picked.count)))
        // Columns read by window, general limit before its scoped variants.
        return picked.sorted {
            ($0.windowMinutes ?? 0, $0.isScopedVariant ? 1 : 0, $0.limitKey)
                < ($1.windowMinutes ?? 0, $1.isScopedVariant ? 1 : 0, $1.limitKey)
        }
    }

    /// When several limits share a window — a general weekly beside
    /// model-scoped weeklies — the unscoped limit represents the slot, because
    /// that is the one comparable across tools. Among equals the tightest one
    /// wins, since that is the limit that will actually stop the user.
    static func representative(of group: [TokenUsageLimitSnapshot]) -> TokenUsageLimitSnapshot? {
        let unscoped = group.filter { !$0.isScopedVariant }
        let candidates = unscoped.isEmpty ? group : unscoped
        return TokenUsageLimitSnapshotStore.mostConstrained(in: candidates) ?? candidates.first
    }

    /// "31%" for window gauges (remaining), "25,000" for credit balances.
    /// Estimated sources carry the mandated tilde prefix.
    func headlineValue(for snapshot: TokenUsageLimitSnapshot) -> String {
        let prefix = snapshot.source == .estimated ? "~" : ""
        if let remaining = snapshot.remainingPercent {
            return "\(prefix)\(formattedPercent(remaining))%"
        }
        if let credits = snapshot.remainingCredits {
            return prefix + (NumberFormatter.tokenUsageFull.string(from: NSNumber(value: credits)) ?? "\(credits)")
        }
        return "—"
    }

    /// Remaining percents floor instead of round: 99.8% remaining must read
    /// "99", never a false "100", and 4.96% must not soften into "5.0".
    func formattedPercent(_ value: Double) -> String {
        if value >= 10 {
            return String(format: "%.0f", value.rounded(.down))
        }
        return String(format: "%.1f", (value * 10).rounded(.down) / 10)
    }

    /// One slot inside a chip: "5h ~31% (20:00)" / "Wk 29% (8/8)". The slot
    /// label names the window so every tool reads on the same basis, and the
    /// parenthesized stamp is that window's reset moment.
    func gaugeText(for gauge: TokenUsageLimitSnapshot) -> String {
        var text = "\(slotLabel(for: gauge)) \(headlineValue(for: gauge))"
        if let resetsAt = gauge.resetsAt {
            text += " (\(resetStamp(for: resetsAt)))"
        }
        return text
    }

    func slotLabel(for gauge: TokenUsageLimitSnapshot) -> String {
        guard let windowLabel = Self.slotLabel(windowMinutes: gauge.windowMinutes) else {
            return gauge.label
        }
        if gauge.aiTool == .antigravity { return windowLabel }
        guard gauge.isScopedVariant else {
            return windowLabel
        }

        // Old on-disk Codex snapshots included the verbose window in `label`.
        // Trim those two legacy suffixes at render time so upgrades do not
        // briefly show "Weekly Wk" before the next capture refreshes them.
        var scopeLabel = gauge.label
        for suffix in [" Weekly", " 5-hour"] where scopeLabel.hasSuffix(suffix) {
            scopeLabel.removeLast(suffix.count)
        }
        return "\(scopeLabel) \(windowLabel)"
    }

    /// The window length as a compact unit, derived from the number rather
    /// than from a table of the windows that happened to exist when this was
    /// written: 300 reads "5h", 10080 reads "Wk", and a window nobody has
    /// shipped yet still gets a sensible label.
    static func slotLabel(windowMinutes: Int?) -> String? {
        guard let minutes = windowMinutes, minutes > 0 else {
            return nil
        }
        if minutes % 10_080 == 0 {
            let weeks = minutes / 10_080
            return weeks == 1 ? "Wk" : "\(weeks)w"
        }
        if minutes % 1_440 == 0 {
            return "\(minutes / 1_440)d"
        }
        if minutes % 60 == 0 {
            return "\(minutes / 60)h"
        }
        return "\(minutes)m"
    }

    /// "12m", "3h", "2d" — the coarsest unit that still says something.
    static func compactDuration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 60 {
            return "\(max(1, minutes))m"
        }
        if minutes < 24 * 60 {
            return "\(minutes / 60)h"
        }
        return "\(minutes / (24 * 60))d"
    }
}

// MARK: - Popover and text formatting

extension TokenMeteringDashboardLimitsPresentation {
    /// Same-day resets show the clock time; later resets show the date.
    func resetStamp(for resetsAt: Date) -> String {
        if Calendar.autoupdatingCurrent.isDate(resetsAt, inSameDayAs: Date()) {
            return TokenUsageLimitSnapshot.shortTimeFormatter.string(from: resetsAt)
        }
        return TokenUsageLimitSnapshot.shortDayFormatter.string(from: resetsAt)
    }

    func chipTooltip(for snapshot: TokenUsageLimitSnapshot) -> String {
        var parts: [String] = []
        if let remaining = snapshot.remainingPercent {
            parts.append(
                TokenMeteringL10n.limitsPercentLeft(formattedPercent(remaining), language: language)
            )
        }
        if let resetsAt = snapshot.resetsAt {
            parts.append(
                TokenMeteringL10n.limitsResetsAt(
                    TokenUsageLimitSnapshot.shortDateFormatter.string(from: resetsAt),
                    language: language
                )
            )
        }
        parts.append(contentsOf: freshnessParts(for: snapshot))
        return parts.joined(separator: " · ")
    }

    /// Where the number came from and how old it is — the part of a limit
    /// reading that a passive, file-backed source makes load-bearing.
    func freshnessParts(for snapshot: TokenUsageLimitSnapshot) -> [String] {
        var parts = [
            TokenMeteringL10n.limitsCapturedAt(
                TokenUsageLimitSnapshot.shortDateFormatter.string(from: snapshot.capturedAt),
                language: language
            )
        ]
        let age = snapshot.age(at: Date())
        if age > Self.staleThreshold {
            parts.append(
                TokenMeteringL10n.limitsAge(Self.compactDuration(age), language: language)
            )
        }
        if snapshot.locallyReset {
            parts.append(TokenMeteringL10n.text(.limitsWindowReset, language: language))
        }
        if snapshot.isExpiredReading {
            parts.append(TokenMeteringL10n.text(.limitsWindowClosedUnread, language: language))
        }
        parts.append(
            TokenMeteringL10n.text(
                snapshot.source == .estimated ? .limitsSourceEstimated : .limitsSourceExact,
                language: language
            )
        )
        return parts
    }
}

// MARK: - Detail rows and value formatting

extension TokenMeteringDashboardLimitsPresentation {
    func detailTitle(for snapshot: TokenUsageLimitSnapshot, in group: ToolGroup) -> String {
        // Antigravity labels already name the pool, which the card omits.
        let name = snapshot.aiTool == .antigravity ? snapshot.label : limitName(for: snapshot, in: group)
        return "\(name) \(headlineValue(for: snapshot))"
    }

}

/// The shared remaining-ratio ring: an arc filled by the remaining fraction,
/// colored by threshold only. Credit balances render a full ring in the
/// default tint because they have no percentage to encode.
struct TokenUsageLimitRing: View {
    let snapshot: TokenUsageLimitSnapshot
    var diameter: CGFloat = 12

    var body: some View {
        let remaining = snapshot.remainingPercent
        // A credit balance has no percentage to encode and fills the ring; a
        // reading whose window closed unread has nothing to encode either, and
        // must not borrow that full ring — an empty track is the only shape
        // that reads as "unknown" rather than as "untouched".
        let fraction = (remaining ?? 100) / 100
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.12), lineWidth: 2)
            if !snapshot.isExpiredReading {
                Circle()
                    .trim(from: 0, to: max(0.02, fraction))
                    .stroke(ringColor(remaining: remaining), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }

    private func ringColor(remaining: Double?) -> Color {
        guard let remaining else {
            return snapshot.aiTool.dashboardTint
        }
        if remaining <= 5 {
            return .red
        }
        if remaining <= 20 {
            return .orange
        }
        return snapshot.aiTool.dashboardTint
    }
}

extension TokenUsageLimitSnapshot {
    /// Short "8/8 12:46" style stamp shared by tooltips and popover detail.
    static let shortDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.setLocalizedDateFormatFromTemplate("Md HH:mm")
        return formatter
    }()

    /// "12:46" — chip reset stamp for a same-day reset.
    static let shortTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.setLocalizedDateFormatFromTemplate("HH:mm")
        return formatter
    }()

    /// "8/8" — chip reset stamp for a reset on a later day.
    static let shortDayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.setLocalizedDateFormatFromTemplate("Md")
        return formatter
    }()
}
