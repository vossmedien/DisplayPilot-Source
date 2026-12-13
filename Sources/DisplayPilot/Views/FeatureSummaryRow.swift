import SwiftUI

struct FeatureSummaryRow: View {
    @Environment(\.featureCenterTextSize) private var textSize
    let descriptor: DisplayPilotFeatureDescriptor
    let runtime: DisplayPilotFeatureRuntimeDisplayState
    @Binding var isEnabled: Bool
    @Binding var isExpanded: Bool
    let canToggle: Bool
    let onConfigure: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: descriptor.systemImage)
                    .featureCenterFont(size: 18, weight: .medium)
                    .foregroundStyle(.tint)
                    .frame(width: 28 * textSize.scale, height: 28 * textSize.scale)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(descriptor.title)
                        .featureCenterFont(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(descriptor.summary)
                        .featureCenterFont(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Toggle(descriptor.title, isOn: $isEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .disabled(!canToggle)
                    .accessibilityLabel(descriptor.title)
                    .accessibilityIdentifier("feature-toggle-\(descriptor.id.rawValue)")
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { FeatureRuntimeBadge(state: runtime); Spacer(); actions }
                VStack(alignment: .leading, spacing: 8) { FeatureRuntimeBadge(state: runtime); actions }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("feature-card-\(descriptor.id.rawValue)")
    }

    private var actions: some View {
        let layout = textSize.usesStackedControls
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            Button(action: onConfigure) {
                Label(L10n.string("feature.openSettings", "Einstellungen"), systemImage: "slider.horizontal.3")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityLabel(L10n.format("feature.settings.for", "Einstellungen für %@", descriptor.title))
            .accessibilityIdentifier("feature-settings-\(descriptor.id.rawValue)")
            Button {
                isExpanded.toggle()
            } label: {
                Label(
                    L10n.string("feature.details", "Details"),
                    systemImage: isExpanded ? "chevron.up" : "chevron.down"
                )
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityLabel(L10n.format("feature.details.for", "Details für %@", descriptor.title))
            .accessibilityValue(isExpanded ? L10n.string("feature.details.expanded", "Aufgeklappt") : L10n.string("feature.details.collapsed", "Eingeklappt"))
            .accessibilityIdentifier("feature-details-\(descriptor.id.rawValue)")
        }
        .buttonStyle(.borderless)
        .featureCenterFont(size: 11)
        .controlSize(textSize.usesStackedControls ? .large : .small)
    }
}
