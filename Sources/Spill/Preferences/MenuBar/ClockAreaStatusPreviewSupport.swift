import AppKit
import SwiftUI

// Sample metric chips for `MenuBarLivePreviewStrip`. Values are deterministic samples so the
// preview reflects layout, typography, chart/text modes, and compact/split options without
// polling live system state.

extension MenuBarLivePreviewStrip {
    var previewItems: [SpillMenuBarStatusItem] {
        SpillMenuBarStatusItem.defaultOrder.filter {
            settings.enabledMenuBarStatusItems.contains($0)
                && SpillMenuBarStatusItem.glanceSupported.contains($0)
                && $0 != .caffeine
        }
    }

    @ViewBuilder
    func metricPreviewChip(for item: SpillMenuBarStatusItem) -> some View {
        let chartSeries = previewChartSeries(for: item)
        let label = previewLabel(for: item)
        let value = chartSeries == nil ? previewValue(for: item) : nil

        Group {
            if let chartSeries, previewUsesStackedLayout {
                VStack(spacing: 0) {
                    if let label {
                        Text(label)
                            .font(.system(size: max(clockPreviewTextSize * 0.56, 7), weight: .semibold))
                    }
                    ClockAreaPreviewChart(series: chartSeries)
                }
            } else {
                HStack(spacing: settings.menuBarStatusCompactMode ? 2.5 : 3.5) {
                    Image(systemName: item.symbolName)
                        .font(.system(size: settings.menuBarStatusCompactMode ? 9.5 : 10.5, weight: .semibold))
                        .symbolRenderingMode(.monochrome)

                    if let chartSeries {
                        ClockAreaPreviewChart(series: chartSeries)
                    } else if previewUsesStackedLayout, let value {
                        VStack(spacing: 0) {
                            if let label {
                                Text(label)
                                    .font(.system(size: max(clockPreviewTextSize * 0.56, 7), weight: .semibold))
                            }
                            Text(value)
                                .font(.system(
                                    size: max(clockPreviewTextSize * 0.80, 9),
                                    weight: settings.menuBarStatusTextBold ? .semibold : .regular,
                                    design: .monospaced
                                ))
                        }
                    } else {
                        if let value {
                            Text(value)
                                .font(.system(
                                    size: settings.menuBarStatusCompactMode
                                        ? max(clockPreviewTextSize * 0.82, 9)
                                        : clockPreviewTextSize,
                                    weight: settings.menuBarStatusTextBold ? .semibold : .light,
                                    design: .monospaced
                                ))
                        }
                    }
                }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .foregroundStyle(Color.primary.opacity(0.88))
    }

    var clockPreviewTextSize: CGFloat {
        let size = CGFloat(settings.menuBarStatusFontSize)
        return min(max(size, 10), 15)
    }

    func previewLabel(for item: SpillMenuBarStatusItem) -> String? {
        switch item {
        case .caffeine:
            return nil
        case .memory where previewUsesStackedLayout:
            return "RAM"
        default:
            return item.shortTitle
        }
    }

    func previewValue(for item: SpillMenuBarStatusItem) -> String? {
        let previewValues: [SpillMenuBarStatusItem: Double] = [
            .cpu: 0.34,
            .memory: 0.62
        ]
        switch item {
        case .caffeine, .gpu:
            return nil
        case .ai:
            switch settings.menuBarTokenDisplayMode {
            case .daily, .cycle:
                return "1.44M"
            case .total:
                return "48.2M"
            case .dailyAndTotal:
                return "1.44M/48.2M"
            }
        case .cpu, .memory:
            return settings.menuBarStatusPrecision.percentText(for: previewValues[item] ?? 0)
        case .network:
            return "↓ 1.2M ↑ 320K"
        }
    }

    func previewChartSeries(for item: SpillMenuBarStatusItem) -> [[Double]]? {
        guard settings.menuBarStatusPresentationStyle(for: item) == .chart else {
            return nil
        }

        switch item {
        case .cpu:
            return [[0.16, 0.38, 0.24, 0.72, 0.34]]
        case .memory:
            return [[0.48, 0.53, 0.57, 0.55, 0.62]]
        case .network:
            return [
                [0.12, 0.58, 0.22, 0.82, 0.42],
                [0.08, 0.24, 0.14, 0.36, 0.18]
            ]
        case .caffeine, .gpu, .ai:
            return nil
        }
    }

    var previewUsesStackedLayout: Bool {
        settings.menuBarStatusLayoutStyle == .stacked
    }

    var previewModeTitle: String {
        var parts = [
            settings.menuBarStatusLayoutStyle.title(appLanguage: language)
        ]
        if settings.menuBarStatusCompactMode {
            parts.append(PreferencesL10n.text(.clockAreaCompactMode, appLanguage: language))
        }
        if settings.menuBarStatusSplitGroups {
            parts.append(PreferencesL10n.text(.clockAreaSplitGroups, appLanguage: language))
        }
        return parts.joined(separator: " · ")
    }
}
