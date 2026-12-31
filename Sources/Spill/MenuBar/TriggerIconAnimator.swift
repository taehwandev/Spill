import AppKit

/// Drives the menu bar trigger icon's animation phase independently of `MenuBarMetricChipView`.
/// That view gets torn down and rebuilt almost every refresh (its segment includes live CPU /
/// memory text, which changes on nearly every tick), so a timer/phase owned by the view itself
/// restarts constantly — read as flickering rather than smooth motion. Owning the timer here, in
/// an object `StatusItemController` starts once and keeps for the app's lifetime, keeps the
/// phase continuous across those rebuilds; views only ever read the current phase and register
/// to be notified of frames, never own timing themselves.
///
/// Every frame re-renders the whole status item on every display, so the icon moves only in
/// short clips (see `TriggerIconMotion`) with long rests between them. While it rests there is
/// no frame timer and nothing redraws — only one one-shot timer waits for the next clip.
@MainActor
final class TriggerIconAnimator {
    static let shared = TriggerIconAnimator()

    private(set) var phase: CGFloat = 0
    var onFrame: (() -> Void)?

    private var style: MenuBarTriggerIconStyle?
    private var clipIndex = 0
    private var frameIndex = 0
    private var frameTimer: Timer?
    private var restTimer: Timer?
    private var areScreensAsleep = false
    private var isSessionInactive = false
    private var workspaceObservers: [NSObjectProtocol] = []

    private init() {
        observeWorkspaceVisibility()
    }

    /// Nobody can see the menu bar while the displays sleep or another user's session is in
    /// front, so the icon stops there instead of waking timers.
    private var isSuspended: Bool {
        areScreensAsleep || isSessionInactive
    }

    private func observeWorkspaceVisibility() {
        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidResignActiveNotification,
            NSWorkspace.sessionDidBecomeActiveNotification,
        ]
        workspaceObservers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.noteWorkspaceVisibility(name)
                }
            }
        }
    }

    private func noteWorkspaceVisibility(_ name: Notification.Name) {
        switch name {
        case NSWorkspace.screensDidSleepNotification:
            areScreensAsleep = true
        case NSWorkspace.screensDidWakeNotification:
            areScreensAsleep = false
        case NSWorkspace.sessionDidResignActiveNotification:
            isSessionInactive = true
        case NSWorkspace.sessionDidBecomeActiveNotification:
            isSessionInactive = false
        default:
            return
        }
        applySuspension()
    }

    private func applySuspension() {
        guard style != nil else { return }
        if isSuspended {
            invalidateTimers()
            returnToRest()
        } else if frameTimer == nil, restTimer == nil {
            scheduleRest()
        }
    }

    /// Idempotent — safe to call every refresh tick. Switching styles restarts from rest.
    func start(for style: MenuBarTriggerIconStyle) {
        guard self.style != style else { return }
        stop()
        self.style = style
        scheduleRest()
    }

    /// Idempotent. Cancels any clip or wait and leaves the icon in its resting pose. Callers
    /// stop this when animation is turned off so no timer is left behind.
    func stop() {
        guard style != nil else { return }
        style = nil
        clipIndex = 0
        invalidateTimers()
        returnToRest()
    }

    private func invalidateTimers() {
        frameTimer?.invalidate()
        frameTimer = nil
        restTimer?.invalidate()
        restTimer = nil
    }

    private func returnToRest() {
        frameIndex = 0
        guard phase != 0 else { return }
        phase = 0
        onFrame?()
    }

    private func scheduleRest() {
        guard let style, !isSuspended else { return }
        restTimer?.invalidate()
        let delay = TimeInterval.random(in: TriggerIconMotion.forStyle(style).restRange)
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.startClip() }
        }
        // The exact moment does not matter, so let the system batch the wake-up.
        timer.tolerance = delay * 0.1
        RunLoop.main.add(timer, forMode: .common)
        restTimer = timer
    }

    private func startClip() {
        guard let style, !isSuspended, frameTimer == nil else { return }
        restTimer?.invalidate()
        restTimer = nil
        frameIndex = 0
        let interval = TriggerIconMotion.forStyle(style).frameInterval
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.advanceFrame() }
        }
        RunLoop.main.add(timer, forMode: .common)
        frameTimer = timer
    }

    private func advanceFrame() {
        // A tick already queued when the clip ended or was cancelled must not restart anything.
        guard let style, frameTimer != nil else { return }
        let motion = TriggerIconMotion.forStyle(style)
        frameIndex += 1
        phase = motion.phase(clip: clipIndex, frame: frameIndex)

        guard frameIndex >= motion.frameCount(clip: clipIndex) else {
            onFrame?()
            return
        }

        frameTimer?.invalidate()
        frameTimer = nil
        frameIndex = 0
        clipIndex = (clipIndex + 1) % motion.clips.count
        onFrame?()
        scheduleRest()
    }
}

#if DEBUG
extension TriggerIconAnimator {
    static func makeForTesting() -> TriggerIconAnimator {
        TriggerIconAnimator()
    }

    var isRunningForTesting: Bool {
        style != nil
    }

    var hasFrameTimerForTesting: Bool {
        frameTimer != nil
    }

    var hasRestTimerForTesting: Bool {
        restTimer != nil
    }

    var clipIndexForTesting: Int {
        clipIndex
    }

    func startClipForTesting() {
        startClip()
    }

    func advanceFrameForTesting() {
        advanceFrame()
    }

    func setScreensAsleepForTesting(_ asleep: Bool) {
        areScreensAsleep = asleep
        applySuspension()
    }

    func setSessionInactiveForTesting(_ inactive: Bool) {
        isSessionInactive = inactive
        applySuspension()
    }
}
#endif
