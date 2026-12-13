import SwiftUI

struct WindowSwitcherPreviewBadge: View {
    let state: WindowSwitcherPreviewState

    var body: some View {
        if let title = state.fallbackTitle {
            if state.unavailableReason == .permissionMissing {
                Button {
                    SystemSettingsService.openPrivacySettings(.screenRecording)
                } label: {
                    badgeLabel(title)
                }
                .buttonStyle(.plain)
                .help(state.fallbackDetail ?? title)
                .accessibilityLabel(title)
                .accessibilityHint(state.fallbackDetail ?? title)
            } else {
                badgeLabel(title)
                    .help(state.fallbackDetail ?? title)
                    .accessibilityLabel(title)
                    .accessibilityHint(state.fallbackDetail ?? title)
            }
        }
    }

    private func badgeLabel(_ title: String) -> some View {
        Label(title, systemImage: state.fallbackSystemImage)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(.regularMaterial, in: Capsule())
    }
}
