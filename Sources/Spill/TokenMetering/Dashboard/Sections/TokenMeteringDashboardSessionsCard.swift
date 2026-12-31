import SwiftUI

/// Work Items beside the breakdown: folder filter, rows that open the detail
/// column, and the rest of the list behind a toggle.
struct TokenMeteringDashboardSessionsCard: View {
    static let collapsedSessionLimit = 5

    @ObservedObject var store: TokenUsageDashboardStore
    let language: TokenMeteringLanguage
    let accent: Color
    let showsPlaceholder: Bool
    @Binding var showsAllSessions: Bool
    let requestClear: (TokenUsageClearScope) -> Void
    @State private var hoveredSessionID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header

            if showsPlaceholder {
                TokenMeteringDashboardLoadingSessionRows()
            } else if store.snapshot.sessions.isEmpty {
                projectFilterBar
                TokenMeteringDashboardEmptyMessage(
                    title: t(.noLocalTokenEvents),
                    detail: t(.noLocalTokenEventsDetail)
                )
            } else {
                projectFilterBar
                sessionList
            }
        }
        .modifier(TokenMeteringDashboardCardSurface())
    }

    private var header: some View {
        HStack(spacing: 4) {
            Text(t(.runs))
                .font(.system(size: 13, weight: .bold))
                .lineLimit(1)
                .help(t(.runsSubtitle))
                .accessibilityAddTraits(.isHeader)
            TokenMeteringInfoButton(title: t(.runsInfoTitle), detail: t(.runsInfoDetail))
            Spacer(minLength: 4)
            Text(TokenMeteringL10n.localEventsDetail(eventCount: store.snapshot.eventCount, language: language))
                .font(.system(size: 10, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var sessionList: some View {
        let allSessions = store.snapshot.sessions
        let visibleSessions = showsAllSessions
            ? allSessions
            : Array(allSessions.prefix(Self.collapsedSessionLimit))

        LazyVStack(spacing: 4) {
            ForEach(visibleSessions) { session in
                sessionRow(session)
            }
        }

        if allSessions.count > Self.collapsedSessionLimit {
            showAllSessionsToggle(totalCount: allSessions.count)
        }
    }

    private func showAllSessionsToggle(totalCount: Int) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.16)) {
                showsAllSessions.toggle()
            }
        } label: {
            HStack(spacing: 4) {
                Text(
                    showsAllSessions
                        ? t(.showFewerRows)
                        : TokenMeteringL10n.showAllRows(count: totalCount, language: language)
                )
                .font(.system(size: 10, weight: .semibold))
                Image(systemName: showsAllSessions ? "chevron.up" : "chevron.down")
                    .font(.system(size: 10, weight: .bold))
            }
            .foregroundStyle(.secondary)
            .frame(minHeight: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func t(_ key: TokenMeteringTextKey) -> String {
        TokenMeteringL10n.text(key, language: language)
    }
}

private extension TokenMeteringDashboardSessionsCard {
    @ViewBuilder
    var projectFilterBar: some View {
        if store.snapshot.projectFilters.count > 2 {
            VStack(alignment: .leading, spacing: 5) {
                Text(t(.folderFilterHeader))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(store.snapshot.projectFilters) { filter in
                            projectFilterPill(filter)
                        }
                    }
                    .padding(.vertical, 1)
                }
            }
        }
    }

    func projectFilterPill(_ filter: TokenUsageDashboardProjectFilter) -> some View {
        let isSelected = store.selectedProjectID == filter.projectID
        return Button {
            store.setSelectedProjectID(filter.projectID)
        } label: {
            HStack(spacing: 5) {
                Text(filter.title)
                    .font(.system(size: 10, weight: isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 160)
                    .fixedSize()
                Text(filter.detail)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(Color.primary.opacity(isSelected ? 0.10 : 0.035), in: Capsule())
            .overlay {
                if isSelected {
                    Capsule().stroke(Color.primary.opacity(0.16), lineWidth: SpillSurfaceStyle.Border.hairlineWidth)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(filter.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private extension TokenMeteringDashboardSessionsCard {
    func sessionRow(_ session: TokenUsageDashboardSessionRow) -> some View {
        let isSelected = store.selectedSessionID == session.id
        let isHovered = hoveredSessionID == session.id
        let isLiveUpdated = store.isLiveUpdated("session:\(session.id)")

        return Button {
            if isSelected {
                store.clearWorkItemSelection()
            } else {
                store.selectSession(session.id)
            }
        } label: {
            sessionRowLabel(session, isSelected: isSelected, isLiveUpdated: isLiveUpdated)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.control, style: .continuous)
                        .fill(
                            isSelected
                                ? accent.opacity(isHovered ? 0.16 : 0.10)
                                : (isHovered ? SpillSurfaceStyle.Surface.interactiveControlFill(isHovered: true) : Color.clear)
                        )
                )
                .overlay {
                    RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.control, style: .continuous)
                        .stroke(
                            isSelected ? accent.opacity(0.28) : Color.primary.opacity(isHovered ? 0.08 : 0.03),
                            lineWidth: SpillSurfaceStyle.Border.hairlineWidth
                        )
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hoveredSessionID = $0 ? session.id : nil }
        .modifier(TokenMeteringLiveUpdateEffect(
            isActive: isLiveUpdated && !isSelected && !isHovered,
            marker: store.liveUpdateMarker,
            cornerRadius: SpillSurfaceStyle.Radius.control
        ))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu {
            if SpillBuildOptions.developerOptionsEnabled {
                Button(role: .destructive) {
                    requestClear(.workItem(session.id))
                    if store.selectedSessionID == session.id {
                        store.clearWorkItemSelection()
                    }
                } label: {
                    Label(t(.clearSelectedWorkItem), systemImage: "trash")
                }
            }
        }
    }

    func sessionRowLabel(
        _ session: TokenUsageDashboardSessionRow,
        isSelected: Bool,
        isLiveUpdated: Bool
    ) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    TokenMeteringLiveUpdateDot(isActive: isLiveUpdated, marker: store.liveUpdateMarker)
                    Text(session.title)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(isSelected ? accent : .primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                HStack(spacing: 4) {
                    Image(systemName: isSelected ? "folder.fill" : "folder")
                        .font(.system(size: 10, weight: .semibold))
                    Text(session.projectTitle)
                        .truncationMode(.middle)
                    Text("· \(session.detail)")
                        .truncationMode(.tail)
                        .layoutPriority(1)
                }
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(session.value)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(isSelected ? accent : .primary)
                .lineLimit(1)
                .fixedSize()
                .contentTransition(.numericText())
                .animation(.snappy(duration: 0.35), value: session.value)
        }
        .help("\(session.title)\n\(session.projectTitle) · \(session.detail)")
    }
}
