import SwiftUI

/// Pinned bottom of the sidebar: a one-line local activity summary, then the
/// agent diagnostics and metering setup, each behind its own popover.
struct TokenMeteringDashboardSidebarUtilities: View {
    @ObservedObject var aiStatusStore: AIStatusStore
    @ObservedObject var settings: SpillSettings
    @ObservedObject var setupActionStore: TokenMeteringSetupActionStore
    let language: TokenMeteringLanguage

    @State private var isDiagnosticsPresented = false
    @State private var isSetupPresented = false

    var body: some View {
        let summary = TokenMeteringDashboardAgentStatusSummary.make(statuses: visibleStatuses)

        VStack(alignment: .leading, spacing: 7) {
            Text(TokenMeteringL10n.localActivity(
                runningTools: summary.runningToolCount,
                processCount: summary.processCount,
                language: language
            ))
            .font(.system(size: 10, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)

            diagnosticsButton(runningTools: summary.runningToolCount)
            setupButton
        }
        // Setup state is read when the dashboard opens and when the detected
        // tools change, not each time the popover opens.
        .onAppear {
            setupActionStore.refresh(installedTools: installedTokenTools)
        }
        .onChange(of: aiStatusStore.detectedStatuses) { _, _ in
            setupActionStore.refresh(installedTools: installedTokenTools)
        }
    }

    private var visibleStatuses: [LocalAIToolStatus] {
        aiStatusStore.statuses.filter { settings.isLocalAIToolVisible($0.kind) }
    }

    private var installedTokenTools: Set<TokenUsageAITool> {
        TokenMeteringToolAvailability.installedTools(from: aiStatusStore.detectedStatuses)
    }

    private func diagnosticsButton(runningTools: Int) -> some View {
        utilityButton(
            icon: "waveform.path.ecg",
            title: t(.agentDiagnostics),
            badge: runningTools > 0
                ? TokenMeteringL10n.runningTools(count: runningTools, language: language)
                : t(.agentIdle),
            tint: runningTools > 0 ? .green : .secondary,
            isPresented: $isDiagnosticsPresented
        ) {
            ViewThatFits(in: .vertical) {
                diagnosticsPanel
                ScrollView(.vertical) { diagnosticsPanel }
            }
            .frame(width: 320)
            .frame(maxHeight: 520)
        }
    }

    private var diagnosticsPanel: some View {
        TokenMeteringDashboardAgentStatusPanel(
            aiStatusStore: aiStatusStore,
            settings: settings,
            language: language,
            appLanguage: settings.appLanguage
        )
        .padding(12)
    }

    private var setupButton: some View {
        utilityButton(
            icon: "wrench.and.screwdriver",
            title: TokenMeteringSetupL10n.text(.setupDashboardTitle, language: language),
            badge: setupActionStore.isInstalled ? t(.setupBadgeConfigured) : t(.setupBadgeNeeded),
            tint: setupActionStore.isInstalled ? .secondary : .orange,
            isPresented: $isSetupPresented
        ) {
            TokenMeteringDashboardSetupPanel(
                aiStatusStore: aiStatusStore,
                setupActionStore: setupActionStore,
                language: language
            )
            .padding(12)
            .frame(width: 320)
        }
    }

    /// Title and badge share a line when they fit; long localized titles push
    /// the badge to a second line instead of truncating either.
    private func utilityButton<PopoverContent: View>(
        icon: String,
        title: String,
        badge: String,
        tint: Color,
        isPresented: Binding<Bool>,
        @ViewBuilder popover: @escaping () -> PopoverContent
    ) -> some View {
        let titleText = Text(title)
            .font(.system(size: 10.5, weight: .semibold))
            .lineLimit(1)
        let badgeText = Text(badge)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(tint)
            .lineLimit(1)

        return Button {
            isPresented.wrappedValue.toggle()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 14)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 4) {
                        titleText.fixedSize()
                        Spacer(minLength: 4)
                        badgeText.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        titleText
                        badgeText
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(
                SpillSurfaceStyle.Surface.interactiveControlFill(isHovered: false),
                in: RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.control, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: SpillSurfaceStyle.Radius.control, style: .continuous)
                    .stroke(SpillSurfaceStyle.Border.controlStroke(), lineWidth: SpillSurfaceStyle.Border.hairlineWidth)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: isPresented, arrowEdge: .trailing) {
            popover()
        }
    }

    private func t(_ key: TokenMeteringTextKey) -> String {
        TokenMeteringL10n.text(key, language: language)
    }
}
