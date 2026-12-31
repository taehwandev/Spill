import AppKit

/// Full-color menu bar kittens (K1 cream tilt, K2 ginger wave, K3 gray loaf, K4 calico pounce),
/// drawn into an unflipped 26 x 18 pt coordinate space with phase in 0...1 (72 frames at 12fps).
@MainActor
enum MenuBarTriggerIconKittenRenderer {
    nonisolated static let canvasWidth: CGFloat = 26
    nonisolated static let canvasHeight: CGFloat = 18
    nonisolated static let aspectRatio: CGFloat = canvasWidth / canvasHeight
    nonisolated static let frameCount: Int = 72

    enum Pose: Int, Hashable, Sendable, CaseIterable {
        case cream = 1
        case cheese
        case gray
        case calico
    }

    /// Exact motion parameters that fully determine what a frame draws. Two frames with
    /// equal `PoseState` are pixel-identical, so the cache reuses one `NSImage` and the
    /// animator sleeps its frame timer across idle plateaus.
    struct PoseState: Hashable, Sendable {
        let primary: Int
        let secondary: Int
        let tertiary: Int

        init(_ primary: CGFloat, _ secondary: CGFloat = 0, _ tertiary: CGFloat = 0) {
            self.primary = Int((primary * 100_000).rounded())
            self.secondary = Int((secondary * 100_000).rounded())
            self.tertiary = Int((tertiary * 100_000).rounded())
        }
    }

    struct MotionCurves: Sendable {
        let t: CGFloat
        let blink: CGFloat
        let lift: CGFloat
        let sway: CGFloat
        let nap: CGFloat
        let yawn: CGFloat
        let wiggle: CGFloat
        let tilt: CGFloat

        init(t: CGFloat) {
            self.t = t
            self.blink = Self.pulse(t, 48, 50, 51, 53)
            let lift = Self.pulse(t, 10, 16, 32, 39)
            self.lift = lift
            self.sway = lift * sin((t - 16) * 0.72)
            self.nap = Self.pulse(t, 8, 18, 40, 52) + Self.pulse(t, 54, 59, 63, 70)
            self.yawn = Self.pulse(t, 13, 20, 22, 28)
            self.wiggle = lift * sin((t - 16) * 0.48)
            self.tilt = Self.pulse(t, 9, 17, 25, 34) - 0.55 * Self.pulse(t, 36, 42, 45, 52)
        }

        private static func ease(_ t: CGFloat, _ start: CGFloat, _ end: CGFloat) -> CGFloat {
            let u = min(1, max(0, (t - start) / (end - start)))
            return u * u * (3 - 2 * u)
        }

        private static func pulse(_ t: CGFloat, _ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
            ease(t, a, b) - ease(t, c, d)
        }
    }

    static func frameIndex(for phase: CGFloat) -> Int {
        guard phase.isFinite else {
            return 0
        }
        let clamped = min(max(phase, 0), 1)
        let raw = Int((clamped * CGFloat(frameCount)).rounded())
        return raw % frameCount
    }

    static func phase(forFrameIndex index: Int) -> CGFloat {
        let wrapped = ((index % frameCount) + frameCount) % frameCount
        return CGFloat(wrapped) / CGFloat(frameCount)
    }

    static func poseState(for pose: Pose, frameIndex: Int) -> PoseState {
        let wrapped = ((frameIndex % frameCount) + frameCount) % frameCount
        let curves = MotionCurves(t: CGFloat(wrapped))
        switch pose {
        case .cream:
            return PoseState(curves.tilt, curves.blink)
        case .cheese:
            return PoseState(curves.lift, curves.sway, curves.blink)
        case .gray:
            return PoseState(curves.nap, curves.yawn)
        case .calico:
            return PoseState(curves.lift, curves.wiggle, curves.blink)
        }
    }

    /// Number of 12fps frames after `frameIndex` until the rendered pose changes.
    /// Returns 1 during active motion and >1 across rest/sleeping plateaus so the
    /// animator can sleep its frame timer without skipping any visible frame.
    static func nextChangedFrameDelta(for pose: Pose, after frameIndex: Int) -> Int {
        let current = poseState(for: pose, frameIndex: frameIndex)
        for delta in 1..<frameCount {
            if poseState(for: pose, frameIndex: frameIndex + delta) != current {
                return delta
            }
        }
        return frameCount
    }

    nonisolated static func iconSize(forHeight height: CGFloat) -> NSSize {
        NSSize(width: (height * aspectRatio).rounded(.toNearestOrAwayFromZero), height: height)
    }

    static func image(pose: Pose, phase: CGFloat, size height: CGFloat) -> NSImage? {
        guard height.isFinite, height > 0 else {
            return nil
        }

        let targetSize = iconSize(forHeight: height)
        let quantizedPhase = self.phase(forFrameIndex: frameIndex(for: phase))
        // AppKit may run the drawing handler off the main thread; without `@Sendable` the
        // closure inherits this type's main actor isolation and traps there.
        let image = NSImage(size: targetSize, flipped: false) { @Sendable rect in
            guard let context = NSGraphicsContext.current?.cgContext else {
                return false
            }
            context.saveGState()
            defer { context.restoreGState() }
            context.setAllowsAntialiasing(true)
            context.setShouldAntialias(true)
            context.scaleBy(x: rect.width / canvasWidth, y: rect.height / canvasHeight)
            KittenDrawing(g: context, pose: pose).render(quantizedPhase)
            return true
        }
        image.isTemplate = false
        return image
    }
}
