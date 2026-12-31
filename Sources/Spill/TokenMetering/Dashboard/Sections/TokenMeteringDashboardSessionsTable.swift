import SwiftUI

struct TokenMeteringDashboardSessionsTable: View {
    static let collapsedSessionLimit = 8

    @ObservedObject var store: TokenUsageDashboardStore
    let language: TokenMeteringLanguage
    let selectedControlAccent: Color
    let showsPlaceholder: Bool
    let requestClear: (TokenUsageClearScope) -> Void
    @State private var hoveredSessionID: String? = nil
    @State private var hoveredProjectFilterID: String? = nil
    @State private var showsAllSessions = false
}

extension TokenMeteringDashboardSessionsTable {
    var body: some View {
        TokenMeteringDashboardPanel(
            title: t(.runs),
            subtitle: t(.runsSubtitle),
            infoTitle: t(.runsInfoTitle),
            infoDetail: t(.runsInfoDetail)
        ) {
            if showsPlaceholder {
                TokenMeteringDashboardLoadingSessionRows(
                    runTitle: t(.run),
                    eventsTitle: t(.events),
                    tokensTitle: t(.tokens)
                )
            } else if store.snapshot.sessions.isEmpty {
                TokenMeteringDashboardEmptyMessage(
                    title: t(.noLocalTokenEvents),
                    detail: t(.noLocalTokenEventsDetail)
                )
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    projectFilterBar
                        .padding(.bottom, 10)

                    HStack(spacing: 12) {
                        TokenMeteringDashboardTableHeader(t(.run))
                        TokenMeteringDashboardTableHeader(t(.events))
                            .frame(width: 150, alignment: .leading)
                        TokenMeteringDashboardTableHeader(t(.tokens))
                            .frame(width: 96, alignment: .trailing)
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)

                    let allSessions = store.snapshot.sessions
                    let visibleSessions = showsAllSessions
                        ? allSessions
                        : Array(allSessions.prefix(Self.collapsedSessionLimit))

                    ForEach(visibleSessions) { session in
                        sessionRow(session)
                    }

                    if allSessions.count > Self.collapsedSessionLimit {
                        showAllSessionsToggle(totalCount: allSessions.count)
                    }
                }
            }
        }
        .onChange(of: store.selectedTool) { _, _ in
            showsAllSessions = false
        }
        .onChange(of: store.selectedPeriod) { _, _ in
            showsAllSessions = false
        }
        .onChange(of: store.selectedProjectID) { _, _ in
            showsAllSessions = false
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
                    .font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 6)
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private var projectFilterBar: some View {
        if store.snapshot.projectFilters.count > 2 {
            VStack(alignment: .leading, spacing: 5) {
                Text(t(.folderFilterHeader))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(store.snapshot.projectFilters) { filter in
                            projectFilterPill(filter)
                        }
                    }
                    .padding(.vertical, 1)
                }
            }
            .padding(.horizontal, 2)
        }
    }
}

extension TokenMeteringDashboardSessionsTable {
    private func projectFilterPill(_ filter: TokenUsageDashboardProjectFilter) -> some View {
        let isHovered = hoveredProjectFilterID == filter.id
        let isSelected = store.selectedProjectID == filter.projectID
        return Button {
            store.setSelectedProjectID(filter.projectID)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: filter.projectID == nil ? "folder" : "folder.fill")
                    .font(.system(size: 10, weight: .bold))
                Text(filter.title)
                    .font(.system(size: 10, weight: .bold))
                    .lineLimit(1)
                Text(filter.detail)
                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                    .foregroundStyle(isSelected ? selectedControlAccent.opacity(0.82) : .secondary)
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? selectedControlAccent : .primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                isSelected
                    ? selectedControlAccent.opacity(0.14)
                    : Color.primary.opacity(isHovered ? 0.075 : 0.035),
                in: Capsule()
            )
            .overlay {
                Capsule()
                    .stroke(
                        isSelected
                            ? selectedControlAccent.opacity(0.28)
                            : Color.primary.opacity(isHovered ? 0.12 : 0.05),
                        lineWidth: 0.5
                    )
            }
            .onHover { hovering in
                hoveredProjectFilterID = hovering ? filter.id : nil
            }
        }
        .buttonStyle(.plain)
    }
}

extension TokenMeteringDashboardSessionsTable {
    private func sessionRow(_ session: TokenUsageDashboardSessionRow) -> some View {
        let isSelected = store.selectedSessionID == session.id
        let liveUpdateID = "session:\(session.id)"
        let isLiveUpdated = store.isLiveUpdated(liveUpdateID)
        let isHovered = hoveredSessionID == session.id

        return Button {
            if isSelected {
                store.clearWorkItemSelection()
            } else {
                store.selectSession(session.id)
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        TokenMeteringLiveUpdateDot(isActive: isLiveUpdated, marker: store.liveUpdateMarker)
                        Text(session.title)
                            .font(.system(size: 11, weight: .bold))
                            .lineLimit(1)
                    }
                    HStack(spacing: 4) {
                        Image(systemName: isSelected ? "folder.fill" : "folder")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(isSelected ? selectedControlAccent : .secondary)
                        Text(session.projectTitle)
                            .font(.system(size: 10, weight: .medium))
                            .lineLimit(1)
                            .foregroundStyle(isSelected ? .primary : .secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(session.detail)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(isSelected ? Color.primary.opacity(0.72) : .secondary)
                    .lineLimit(1)
                    .frame(width: 150, alignment: .leading)
                Text(session.value)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .frame(width: 96, alignment: .trailing)
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.35), value: session.value)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .foregroundStyle(isSelected ? selectedControlAccent : .primary)
            .background(
                ZStack {
                    if isSelected {
                        selectedControlAccent.opacity(isHovered ? 0.16 : 0.10)
                    } else if isHovered {
                        SpillSurfaceStyle.Surface.interactiveControlFill(isHovered: true)
                    } else {
                        Color.clear
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.control, style: .continuous))
            )
            .overlay {
                RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.control, style: .continuous)
                    .stroke(
                        isSelected
                            ? selectedControlAccent.opacity(0.24)
                            : Color.primary.opacity(isHovered ? 0.08 : 0.03),
                        lineWidth: SpillSurfaceStyle.Border.hairlineWidth
                    )
            }
            .animation(SpillSurfaceStyle.Hover.animation, value: isHovered)
            .onHover { hovering in
                hoveredSessionID = hovering ? session.id : nil
            }
            .modifier(TokenMeteringLiveUpdateEffect(isActive: isLiveUpdated && !isSelected && !isHovered, marker: store.liveUpdateMarker, cornerRadius: SpillSurfaceStyle.Radius.control))
        }
        .buttonStyle(.plain)
        .padding(.top, 6)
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

    private func t(_ key: TokenMeteringTextKey) -> String {
        TokenMeteringL10n.text(key, language: language)
    }
}
