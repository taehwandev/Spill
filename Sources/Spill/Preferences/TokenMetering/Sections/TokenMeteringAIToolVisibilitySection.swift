import SwiftUI

struct TokenMeteringAIToolVisibilitySection: View {
    @ObservedObject var settings: SpillSettings
    let language: TokenMeteringLanguage

    private func t(_ key: TokenMeteringTextKey) -> String {
        TokenMeteringL10n.text(key, language: language)
    }

    var body: some View {
        let kinds = TokenMeteringToolAvailability.supportedLocalToolKinds

        VStack(alignment: .leading, spacing: 12) {
            Text(t(.aiToolVisibilityDetail))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 0) {
                ForEach(Array(kinds.enumerated()), id: \.element) { index, kind in
                    if index > 0 {
                        Divider()
                    }
                    visibilityRow(for: kind)
                }
            }
        }
    }

    private func visibilityRow(for kind: LocalAIToolKind) -> some View {
        let isVisible = settings.isLocalAIToolVisible(kind)
        let tint = kind.dashboardTint

        return HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(tint.opacity(isVisible ? 0.95 : 0.28))
                .frame(width: 10, height: 10)

            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(isVisible ? .primary : .secondary)
                Text(isVisible ? t(.aiToolVisibilityVisible) : t(.aiToolVisibilityHidden))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isVisible ? tint : .secondary)
            }

            Spacer(minLength: 8)

            Toggle(
                kind.title,
                isOn: Binding(
                    get: { settings.isLocalAIToolVisible(kind) },
                    set: { settings.setLocalAITool(kind, isVisible: $0) }
                )
            )
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
        }
        .padding(.vertical, 8)
    }
}
