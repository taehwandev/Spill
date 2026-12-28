import ApplicationServices
import CoreGraphics

/// Frames to return windows to after window actions, kept per window.
struct WindowFrameRestoreHistory {
    private struct Entry {
        let window: AXUIElement
        var frames: [CGRect]
    }

    /// Ordered from the least to the most recently moved window.
    private var entries: [Entry] = []
    private let maxDepth: Int
    private let maxWindows: Int

    init(maxDepth: Int = 20, maxWindows: Int = 32) {
        self.maxDepth = max(1, maxDepth)
        self.maxWindows = max(1, maxWindows)
    }

    func frames(for window: AXUIElement) -> [CGRect] {
        index(of: window).map { entries[$0].frames } ?? []
    }

    func canRestore(_ window: AXUIElement) -> Bool {
        index(of: window) != nil
    }

    func nextRestoreFrame(for window: AXUIElement) -> CGRect? {
        frames(for: window).last
    }

    mutating func record(_ frame: CGRect, for window: AXUIElement) {
        var frames = frames(for: window)
        frames.append(frame)
        if frames.count > maxDepth {
            frames.removeFirst(frames.count - maxDepth)
        }

        if let index = index(of: window) {
            entries.remove(at: index)
        }
        entries.append(Entry(window: window, frames: frames))
        // Closed windows are never restored, so the cap is what removes them.
        if entries.count > maxWindows {
            entries.removeFirst(entries.count - maxWindows)
        }
    }

    mutating func confirmRestore(for window: AXUIElement) {
        guard let index = index(of: window) else {
            return
        }

        _ = entries[index].frames.popLast()
        if entries[index].frames.isEmpty {
            entries.remove(at: index)
        }
    }

    /// Applies a window move and keeps the history consistent with its outcome.
    mutating func move(
        _ window: AXUIElement,
        from currentFrame: CGRect,
        to targetFrame: CGRect,
        isRestore: Bool,
        setFrame: (CGRect) -> Bool
    ) -> Bool {
        let previousEntries = entries
        if !isRestore, !Self.isSameFrame(currentFrame, targetFrame) {
            record(currentFrame, for: window)
        }

        guard setFrame(targetFrame) else {
            entries = previousEntries
            return false
        }

        if isRestore {
            confirmRestore(for: window)
        }

        return true
    }

    private func index(of window: AXUIElement) -> Int? {
        entries.firstIndex { CFEqual($0.window, window) }
    }

    private static func isSameFrame(_ lhs: CGRect, _ rhs: CGRect, tolerance: CGFloat = 2) -> Bool {
        abs(lhs.minX - rhs.minX) <= tolerance
            && abs(lhs.minY - rhs.minY) <= tolerance
            && abs(lhs.width - rhs.width) <= tolerance
            && abs(lhs.height - rhs.height) <= tolerance
    }
}
