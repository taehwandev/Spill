import Foundation

/// The menu bar trigger is one of four monochrome cats.
enum MenuBarTriggerIconStyle: String, CaseIterable, Identifiable, Sendable {
    case catLoaf = "cat_loaf"
    case catBackview = "cat_backview"
    case catStretch = "cat_stretch"
    case catPawWash = "cat_paw_wash"

    /// New installs, and any saved value that is neither a current nor a replaced cat.
    static let defaultStyle: MenuBarTriggerIconStyle = .catLoaf

    /// The cats this set replaced, so a chosen cat carries over to its successor. Every
    /// older style (`spill`, `drop_*`, `kitten_*`, `cat`, ...) takes the default.
    private static let replacedStyles: [String: MenuBarTriggerIconStyle] = [
        "cat_sleeping": .catLoaf,
        "cat_walking": .catStretch,
        "cat_peeking": .catPawWash,
        "cat_line": .catBackview,
    ]

    static func normalized(rawValue: String?) -> MenuBarTriggerIconStyle {
        guard let rawValue else { return defaultStyle }
        return MenuBarTriggerIconStyle(rawValue: rawValue) ?? replacedStyles[rawValue] ?? defaultStyle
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
        case .catLoaf:
            return .triggerCatLoaf
        case .catBackview:
            return .triggerCatBackview
        case .catStretch:
            return .triggerCatStretch
        case .catPawWash:
            return .triggerCatPawWash
        }
    }

    private var subtitleKey: AppTextKey {
        switch self {
        case .catLoaf:
            return .triggerCatLoafSubtitle
        case .catBackview:
            return .triggerCatBackviewSubtitle
        case .catStretch:
            return .triggerCatStretchSubtitle
        case .catPawWash:
            return .triggerCatPawWashSubtitle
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
