import Combine
import XCTest
@testable import Spill

@MainActor
final class SettingsChangeObservationTests: XCTestCase {
    func testHotKeyToggleCallbackReadsTheNewValue() async {
        let settings = makeSettings()
        for enabled in [!settings.hotKeyEnabled, settings.hotKeyEnabled] {
            await assertDelivery(
                of: enabled,
                name: "hot_key_enabled",
                observe: { HotKeySettingsObservation.observe(settings: settings, onChange: $0) },
                change: { settings.hotKeyEnabled = enabled },
                read: { settings.hotKeyEnabled }
            )
        }
    }

    func testWindowShortcutCallbackReadsTheNewKeys() async {
        let settings = makeSettings()
        var keys = settings.windowActionShortcutKeys
        keys[.leftHalf] = WindowActionShortcutKey.off
        XCTAssertNotEqual(keys, settings.windowActionShortcutKeys)

        await assertDelivery(
            of: keys,
            name: "window_action_shortcuts",
            observe: { HotKeySettingsObservation.observe(settings: settings, onChange: $0) },
            change: { settings.windowActionShortcutKeys = keys },
            read: { settings.windowActionShortcutKeys }
        )
    }

    func testDisablingEveryStatusItemCallbackReadsTheEmptySet() async {
        let settings = makeSettings()
        settings.enabledMenuBarStatusItems = [.cpu]

        await assertDelivery(
            of: [],
            name: "menu_bar_status_items",
            observe: { MenuBarItemSettingsObservation.observe(settings: settings, onChange: $0) },
            change: { settings.enabledMenuBarStatusItems = [] },
            read: { settings.enabledMenuBarStatusItems }
        )
    }

    func testSleepGuardCallbacksReadTheNewValues() async {
        let settings = makeSettings()
        let observe = { (onChange: @escaping (String) -> Void) in
            MenuBarItemSettingsObservation.observe(settings: settings, onChange: onChange)
        }
        let showsRemaining = !settings.sleepGuardShowsRemainingInMenuBar
        await assertDelivery(
            of: showsRemaining,
            name: "sleep_guard_menu_bar_remaining",
            observe: observe,
            change: { settings.sleepGuardShowsRemainingInMenuBar = showsRemaining },
            read: { settings.sleepGuardShowsRemainingInMenuBar }
        )
        let duration = SleepGuardDuration.allCases.first { $0 != settings.sleepGuardDefaultDuration }!
        await assertDelivery(
            of: duration,
            name: "sleep_guard_default_duration",
            observe: observe,
            change: { settings.sleepGuardDefaultDuration = duration },
            read: { settings.sleepGuardDefaultDuration }
        )
        let keepsAwake = !settings.sleepGuardKeepsDisplayAwake
        await assertDelivery(
            of: keepsAwake,
            name: "sleep_guard_keep_display_awake",
            observe: observe,
            change: { settings.sleepGuardKeepsDisplayAwake = keepsAwake },
            read: { settings.sleepGuardKeepsDisplayAwake }
        )
    }

    private func assertDelivery<Value: Equatable>(
        of expected: Value,
        name: String,
        observe: (@escaping (String) -> Void) -> [AnyCancellable],
        change: () -> Void,
        read: @escaping () -> Value,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        let delivered = expectation(description: name)
        let observations = observe { changedName in
            XCTAssertEqual(changedName, name, file: file, line: line)
            XCTAssertEqual(read(), expected, file: file, line: line)
            delivered.fulfill()
        }
        defer { observations.forEach { $0.cancel() } }

        change()
        await fulfillment(of: [delivered], timeout: 1)
    }

    private func makeSettings() -> SpillSettings {
        let suiteName = "dev.spill.tests.settings-observation.\(UUID().uuidString)"
        addTeardownBlock {
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }
        return SpillSettings(defaults: UserDefaults(suiteName: suiteName)!)
    }
}
