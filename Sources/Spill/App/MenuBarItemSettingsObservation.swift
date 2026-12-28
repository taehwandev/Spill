import Combine
import Foundation

/// Delivers status item and Sleep Guard preference invalidation after @Published willSet.
@MainActor
enum MenuBarItemSettingsObservation {
    static func observe(
        settings: SpillSettings,
        onChange: @escaping (String) -> Void
    ) -> [AnyCancellable] {
        [
            settings.$enabledMenuBarStatusItems.dropFirst()
                .receive(on: RunLoop.main)
                .sink { _ in onChange("menu_bar_status_items") },
            settings.$sleepGuardShowsRemainingInMenuBar.dropFirst()
                .receive(on: RunLoop.main)
                .sink { _ in onChange("sleep_guard_menu_bar_remaining") },
            settings.$sleepGuardDefaultDuration.dropFirst()
                .receive(on: RunLoop.main)
                .sink { _ in onChange("sleep_guard_default_duration") },
            settings.$sleepGuardKeepsDisplayAwake.dropFirst()
                .receive(on: RunLoop.main)
                .sink { _ in onChange("sleep_guard_keep_display_awake") }
        ]
    }
}
