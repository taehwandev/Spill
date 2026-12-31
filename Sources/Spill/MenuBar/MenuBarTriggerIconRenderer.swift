import AppKit

@MainActor
enum MenuBarTriggerIconRenderer {
    private struct FrameKey: Hashable {
        let style: MenuBarTriggerIconStyle
        let phaseStep: Int
        let size: Double
    }

    private struct KittenFrameKey: Hashable {
        let pose: MenuBarTriggerIconKittenRenderer.Pose
        let state: MenuBarTriggerIconKittenRenderer.PoseState
        let size: Double
    }

    /// Renderers draw with fixed colors or template alpha, so a frame depends only on style,
    /// phase, and size. Color kittens key on their exact `PoseState` so identical rest/nap
    /// frames share one cached `NSImage` instance; other styles quantize to 1/100 of a cycle.
    private static let phaseStepsPerCycle: CGFloat = 100
    private static var frames: [FrameKey: NSImage] = [:]
    private static var kittenFrames: [KittenFrameKey: NSImage] = [:]

    static func image(
        style: MenuBarTriggerIconStyle,
        phase: CGFloat = 0,
        size: CGFloat = 13
    ) -> NSImage? {
        guard phase.isFinite, size.isFinite else {
            return render(style: style, phase: phase, size: size)
        }

        if let pose = style.kittenPose {
            let frameIndex = MenuBarTriggerIconKittenRenderer.frameIndex(for: phase)
            let state = MenuBarTriggerIconKittenRenderer.poseState(for: pose, frameIndex: frameIndex)
            let key = KittenFrameKey(pose: pose, state: state, size: Double(size))
            if let cached = kittenFrames[key] {
                return cached
            }
            let quantizedPhase = MenuBarTriggerIconKittenRenderer.phase(forFrameIndex: frameIndex)
            guard let image = MenuBarTriggerIconKittenRenderer.image(
                pose: pose,
                phase: quantizedPhase,
                size: size
            ) else {
                return nil
            }
            kittenFrames[key] = image
            return image
        }

        let step = Int((phase * phaseStepsPerCycle).rounded())
        let key = FrameKey(style: style, phaseStep: step, size: Double(size))
        if let cached = frames[key] {
            return cached
        }

        guard let image = render(style: style, phase: CGFloat(step) / phaseStepsPerCycle, size: size) else {
            return nil
        }
        frames[key] = image
        return image
    }

    private static func render(style: MenuBarTriggerIconStyle, phase: CGFloat, size: CGFloat) -> NSImage? {
        if let pose = style.kittenPose {
            return MenuBarTriggerIconKittenRenderer.image(pose: pose, phase: phase, size: size)
        }
        if let character = style.character {
            return MenuBarTriggerIconCharacterRenderer.image(character: character, phase: phase, size: size)
        }
        return MenuBarTriggerIconDropletRenderer.image(phase: phase, size: size)
    }
}
