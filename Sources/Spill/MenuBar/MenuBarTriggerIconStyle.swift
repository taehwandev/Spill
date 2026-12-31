import Foundation

/// The menu bar trigger is one of four monochrome cats.
enum MenuBarTriggerIconStyle: String, CaseIterable, Identifiable, Sendable {
    // The raw values are new on purpose: every earlier style (`spill`, `drop_*`,
    // `kitten_*`, `cat`, `liquid`, `symbolized_s`) normalizes to the line cat.
    case catLine = "cat_line"
    case catSleeping = "cat_sleeping"
    case catPeeking = "cat_peeking"
    case catWalking = "cat_walking"

    /// New installs, and any saved value that is not one of the four cats.
    static let defaultStyle: MenuBarTriggerIconStyle = .catLine

    static func normalized(rawValue: String?) -> MenuBarTriggerIconStyle {
        rawValue.flatMap(MenuBarTriggerIconStyle.init(rawValue:)) ?? defaultStyle
    }

    var id: String {
        rawValue
    }

    var title: String {
        title(appLanguage: .persisted())
    }

    func title(appLanguage: SpillAppLanguage) -> String {
        AppL10n.text(titleKey, appLanguage: appLanguage)
    }

    var subtitle: String {
        subtitle(appLanguage: .persisted())
    }

    func subtitle(appLanguage: SpillAppLanguage) -> String {
        AppL10n.text(subtitleKey, appLanguage: appLanguage)
    }

    private var titleKey: AppTextKey {
        switch self {
        case .catLine:
            return .triggerCatLine
        case .catSleeping:
            return .triggerCatSleeping
        case .catPeeking:
            return .triggerCatPeeking
        case .catWalking:
            return .triggerCatWalking
        }
    }

    private var subtitleKey: AppTextKey {
        switch self {
        case .catLine:
            return .triggerCatLineSubtitle
        case .catSleeping:
            return .triggerCatSleepingSubtitle
        case .catPeeking:
            return .triggerCatPeekingSubtitle
        case .catWalking:
            return .triggerCatWalkingSubtitle
        }
    }

    var usesPerformanceEffect: Bool {
        false
    }

    /// Every style animates, driven by `TriggerIconAnimator`.
    var animates: Bool {
        true
    }

    var usesCustomRenderer: Bool {
        true
    }

    var requiredStatusModules: Set<SpillStatusModule> {
        usesPerformanceEffect ? [.cpu, .memory, .network] : []
    }

    /// Fallback glyph for the rare case the drawn cat is unavailable.
    var symbolName: String {
        "cat.fill"
    }
}
