import SwiftUI

struct FeatureCenterStatusSummary: View {
    let enabled: Int
    let disabled: Int
    let blocked: Int

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { counts }
            VStack(alignment: .leading, spacing: 6) { counts }
        }
        .accessibilityIdentifier("feature-center-status-summary")
    }

    @ViewBuilder
    private var counts: some View {
        status(enabled, title: L10n.string("feature.summary.enabled", "Eingeschaltet"), color: .primary)
        status(disabled, title: L10n.string("feature.summary.disabled", "Ausgeschaltet"), color: .secondary)
        if blocked > 0 {
            status(blocked, title: L10n.string("feature.summary.blocked", "Blockiert"), color: .orange)
        }
    }

    private func status(_ value: Int, title: String, color: Color) -> some View {
        Text("\(value) \(title)")
            .featureCenterFont(.caption, weight: .semibold)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.10), in: Capsule())
    }
}
