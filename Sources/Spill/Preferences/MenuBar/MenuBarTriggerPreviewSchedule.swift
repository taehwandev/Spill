import SwiftUI

/// Ticks only when the previewed pose changes, so a resting preview redraws nothing.
struct MenuBarTriggerPreviewSchedule: TimelineSchedule {
    let style: MenuBarTriggerIconStyle
    let start: Date

    func entries(from date: Date, mode: TimelineScheduleMode) -> AnySequence<Date> {
        let offsets = MenuBarTriggerPreviewClock.frameOffsets(for: style)
        let cycle = MenuBarTriggerPreviewClock.cycleDuration(for: style)
        let start = start
        let firstCycle = max(0, (date.timeIntervalSince(start) / cycle).rounded(.down))

        return AnySequence { () -> AnyIterator<Date> in
            var cycleIndex = firstCycle
            var offsetIndex = 0
            return AnyIterator {
                while true {
                    if offsetIndex == offsets.count {
                        offsetIndex = 0
                        cycleIndex += 1
                    }
                    let entry = start.addingTimeInterval(cycleIndex * cycle + offsets[offsetIndex])
                    offsetIndex += 1
                    if entry >= date {
                        return entry
                    }
                }
            }
        }
    }
}
