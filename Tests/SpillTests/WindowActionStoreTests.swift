import ApplicationServices
import CoreGraphics
import XCTest
@testable import Spill

@MainActor
final class WindowActionStoreTests: XCTestCase {
    func testInitializationDoesNotReadFocusedWindow() {
        let controller = FakeFocusedWindowController()
        _ = WindowActionStore(
            controller: controller,
            isAccessibilityTrusted: { true }
        )

        XCTAssertEqual(controller.focusedWindowCallCount, 0)
        XCTAssertEqual(controller.performCallCount, 0)
    }

    func testRefreshSkipsFocusedWindowLookupWhenAccessibilityIsUntrusted() {
        let controller = FakeFocusedWindowController()
        let store = WindowActionStore(
            controller: controller,
            isAccessibilityTrusted: { false }
        )

        store.refresh()

        XCTAssertEqual(controller.focusedWindowCallCount, 0)
        XCTAssertTrue(store.actions.allSatisfy { action in
            if case .permissionRequired("Accessibility") = action.state {
                return true
            }

            return false
        })
    }

    func testRefreshReadsFocusedWindowOnlyWhenAccessibilityIsTrusted() {
        let controller = FakeFocusedWindowController()
        controller.window = AXUIElementCreateApplication(1001)
        let store = WindowActionStore(
            controller: controller,
            isAccessibilityTrusted: { true }
        )

        store.refresh()

        XCTAssertEqual(controller.focusedWindowCallCount, 1)
        XCTAssertEqual(store.actions.first { $0.kind == .window(.leftHalf) }?.state, .enabled)
    }

    func testRestoreIsEnabledOnlyForTheFocusedWindowWithSavedFrames() {
        let controller = FakeFocusedWindowController()
        controller.window = AXUIElementCreateApplication(1001)
        let store = WindowActionStore(
            controller: controller,
            isAccessibilityTrusted: { true }
        )
        func restoreState() -> SpillActionState? {
            store.actions.first { $0.kind == .window(.restore) }?.state
        }

        store.refresh()
        _ = store.perform(.leftHalf)
        XCTAssertEqual(restoreState(), .enabled)

        controller.window = AXUIElementCreateApplication(1002)
        store.refresh()
        XCTAssertEqual(restoreState(), .disabled(reason: "No saved frame"))

        controller.window = AXUIElementCreateApplication(1001)
        store.refresh()
        XCTAssertEqual(restoreState(), .enabled)
    }

    func testPerformSkipsControllerWhenAccessibilityIsUntrusted() {
        let controller = FakeFocusedWindowController()
        let store = WindowActionStore(
            controller: controller,
            isAccessibilityTrusted: { false }
        )

        let result = store.perform(.leftHalf)

        XCTAssertEqual(result, .permissionRequired("Accessibility"))
        XCTAssertEqual(controller.performCallCount, 0)
        XCTAssertEqual(controller.focusedWindowCallCount, 0)
    }
}

@MainActor
private final class FakeFocusedWindowController: FocusedWindowControlling {
    var window: AXUIElement?
    var focusedWindowCallCount = 0
    var performCallCount = 0
    var performResult: SpillActionResult = .success

    func focusedWindow() -> AXUIElement? {
        focusedWindowCallCount += 1
        return window
    }

    func perform(_ kind: WindowActionKind, restoreHistory: inout WindowFrameRestoreHistory) -> SpillActionResult {
        performCallCount += 1
        if performResult == .success, let window {
            restoreHistory.record(CGRect(x: 10, y: 10, width: 400, height: 300), for: window)
        }

        return performResult
    }
}
