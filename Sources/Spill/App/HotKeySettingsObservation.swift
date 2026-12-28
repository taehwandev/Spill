import Combine
import Foundation

/// Delivers hotkey preference invalidation after @Published willSet.
@MainActor
enum HotKeySettingsObservation {
    static func observe(
        settings: SpillSettings,
        onChange: @escaping (String) -> Void
    ) -> [AnyCancellable] {
        [
            settings.$hotKeyEnabled.dropFirst()
                .receive(on: RunLoop.main)
                .sink { _ in onChange("hot_key_enabled") },
            settings.$windowActionShortcutKeys.dropFirst()
                .receive(on: RunLoop.main)
                .sink { _ in onChange("window_action_shortcuts") }
        ]
    }
}
