import SwiftUI

/// Left column: the period total across tools (it never shrinks when a Work
/// Item or a tool is selected), one row per AI tool with its limits, and the
/// local utilities pinned at the bottom.
struct TokenMeteringDashboardSidebar: View {
    @ObservedObject var store: TokenUsageDashboardStore
    @ObservedObject var cloudServiceStatusStore: CloudServiceStatusStore
    @ObservedObject var aiStatusStore: AIStatusStore
    @ObservedObject var settings: SpillSettings
    let setupActionStore: TokenMeteringSetupActionStore
    let language: TokenMeteringLanguage
    let limitsPresentation: TokenMeteringDashboardLimitsPresentation

    @State private var isAllHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let allFilter = store.snapshot.toolFilters.first(where: { $0.tool == nil }) {
                allSummaryButton(allFilter)
                    .padding(12)
            }

            sectionHeader

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(store.snapshot.toolFilters.filter { $0.tool != nil }) { filter in
                        toolItem(filter)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(t(.aiToolHeader))

            Spacer(minLength: 0)

            Divider()
                .background(Color.primary.opacity(0.06))

            TokenMeteringDashboardSidebarUtilities(
                aiStatusStore: aiStatusStore,
                settings: settings,
                setupActionStore: setupActionStore,
                language: language
            )
            .padding(12)
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .background(Color.primary.opacity(0.018))
    }

    private var sectionHeader: some View {
        HStack(spacing: 4) {
            Text(t(.dashboardToolsSection))
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .help(t(.aiToolDistributionSubtitle))
            TokenMeteringInfoButton(title: t(.aiToolInfoTitle), detail: t(.aiToolInfoDetail))
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
    }

    private func toolItem(_ filter: TokenUsageDashboardToolFilter) -> some View {
        TokenMeteringDashboardSidebarToolItem(
            filter: filter,
            store: store,
            cloudServiceStatusStore: cloudServiceStatusStore,
            aiStatusStore: aiStatusStore,
            appLanguage: settings.appLanguage,
            limitsPresentation: limitsPresentation
        )
    }

    private func allSummaryButton(_ filter: TokenUsageDashboardToolFilter) -> some View {
        let isSelected = store.selectedTool == nil
        return Button {
            store.setSelectedTool(nil)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "square.grid.2x2.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                    Text(filter.title)
                        .font(.system(size: 12, weight: .bold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(filter.tokenValue ?? "")
                        .redacted(reason: store.isAwaitingSelection ? .placeholder : [])
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .lineLimit(1)
                        .fixedSize()
                }

                Text(TokenMeteringL10n.localEventsDetail(eventCount: filter.eventCount ?? 0, language: language))
                    .redacted(reason: store.isAwaitingSelection ? .placeholder : [])
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.tile, style: .continuous)
                    .fill(
                        isSelected
                            ? Color.primary.opacity(0.09)
                            : SpillSurfaceStyle.Surface.interactiveControlFill(isHovered: isAllHovered)
                    )
            )
            .overlay {
                RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.tile, style: .continuous)
                    .stroke(
                        isSelected ? Color.primary.opacity(0.18) : SpillSurfaceStyle.Border.controlStroke(isHovered: isAllHovered),
                        lineWidth: SpillSurfaceStyle.Border.hairlineWidth
                    )
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isAllHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func t(_ key: TokenMeteringTextKey) -> String {
        TokenMeteringL10n.text(key, language: language)
    }
}
