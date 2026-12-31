import CoreGraphics
import Foundation

enum MenuBarTriggerIconStyle: String, CaseIterable, Identifiable, Sendable {
    case spill
    // Droplet characters. The raw values are new on purpose: the retired
    // `cat`, `liquid` and `symbolized_s` styles normalize to the drop, so an
    // old saved choice does not silently turn into one of these.
    case dropCat = "drop_cat"
    case dropBunny = "drop_bunny"
    case dropFish = "drop_fish"
    // Full-color kittens (K1-K4). Uses fresh raw values distinct from the
    // retired `cat`, `liquid`, and `symbolized_s` identifiers.
    case kittenCream = "kitten_cream"
    case kittenCheese = "kitten_cheese"
    case kittenGray = "kitten_gray"
    case kittenCalico = "kitten_calico"

    /// Fallback for unknown/retired raw values and existing installs with no saved choice.
    static let defaultStyle: MenuBarTriggerIconStyle = .spill
    /// Default for brand-new installations with no prior Spill defaults.
    static let freshInstallDefaultStyle: MenuBarTriggerIconStyle = .kittenCream

    static let selectableCases: [MenuBarTriggerIconStyle] = [
        .kittenCream, .kittenCheese, .kittenGray, .kittenCalico,
        .spill, .dropCat, .dropBunny, .dropFish
    ]

    static func normalized(rawValue: String?) -> MenuBarTriggerIconStyle {
        guard let rawValue,
              let style = MenuBarTriggerIconStyle(rawValue: rawValue),
              selectableCases.contains(style)
        else {
            return defaultStyle
        }

        return style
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
        case .spill:
            return .triggerDrop
        case .dropCat:
            return .triggerDropCat
        case .dropBunny:
            return .triggerDropBunny
        case .dropFish:
            return .triggerDropFish
        case .kittenCream:
            return .triggerKittenCream
        case .kittenCheese:
            return .triggerKittenCheese
        case .kittenGray:
            return .triggerKittenGray
        case .kittenCalico:
            return .triggerKittenCalico
        }
    }

    private var subtitleKey: AppTextKey {
        switch self {
        case .spill:
            return .triggerDropSubtitle
        case .dropCat:
            return .triggerDropCatSubtitle
        case .dropBunny:
            return .triggerDropBunnySubtitle
        case .dropFish:
            return .triggerDropFishSubtitle
        case .kittenCream:
            return .triggerKittenCreamSubtitle
        case .kittenCheese:
            return .triggerKittenCheeseSubtitle
        case .kittenGray:
            return .triggerKittenGraySubtitle
        case .kittenCalico:
            return .triggerKittenCalicoSubtitle
        }
    }

    var usesPerformanceEffect: Bool {
        false
    }

    /// Every style animates, driven by `TriggerIconAnimator`.
    var animates: Bool {
        true
    }

    /// The monochrome cat always sways its tail, faster under load; color kittens run
    /// their 12fps pose cycle with idle sleeps; the remaining styles move in short bursts.
    var loopsContinuously: Bool {
        character == .cat
    }

    var usesCustomRenderer: Bool {
        true
    }

    var isColorKitten: Bool {
        kittenPose != nil
    }

    var isMonochromeTemplate: Bool {
        character != nil
    }

    var iconAspectRatio: CGFloat {
        isColorKitten ? MenuBarTriggerIconKittenRenderer.aspectRatio : 1
    }

    func iconSize(forHeight height: CGFloat) -> CGSize {
        if isColorKitten {
            return MenuBarTriggerIconKittenRenderer.iconSize(forHeight: height)
        }
        return CGSize(width: height, height: height)
    }

    /// The monochrome character drawn by `MenuBarTriggerIconCharacterRenderer`, if any.
    var character: MenuBarTriggerIconCharacterRenderer.Character? {
        switch self {
        case .dropCat:
            return .cat
        case .dropBunny:
            return .bunny
        case .dropFish:
            return .fish
        case .spill, .kittenCream, .kittenCheese, .kittenGray, .kittenCalico:
            return nil
        }
    }

    /// The color kitten pose drawn by `MenuBarTriggerIconKittenRenderer`, if any.
    var kittenPose: MenuBarTriggerIconKittenRenderer.Pose? {
        switch self {
        case .kittenCream:
            return .cream
        case .kittenCheese:
            return .cheese
        case .kittenGray:
            return .gray
        case .kittenCalico:
            return .calico
        case .spill, .dropCat, .dropBunny, .dropFish:
            return nil
        }
    }

    var requiredStatusModules: Set<SpillStatusModule> {
        usesPerformanceEffect ? [.cpu, .memory, .network] : []
    }

    func symbolName(isActive: Bool) -> String {
        switch self {
        case .spill:
            return isActive ? "drop.circle.fill" : "drop.fill"
        case .dropCat, .kittenCream, .kittenCheese, .kittenGray, .kittenCalico:
            return "cat.fill"
        case .dropBunny:
            return "hare.fill"
        case .dropFish:
            return "fish.fill"
        }
    }
}
