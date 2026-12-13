import SwiftUI

struct FeatureSetupCard: View {
    let descriptor: DisplayPilotFeatureDescriptor
    @ObservedObject var store: FeatureSetupStore
    let onPreview: () -> Void
    let onConfigureLater: () -> Void

    private var isSelected: Bool { store.draft.selectedIDs.contains(descriptor.id) }
    private var needsSeparateSetup: Bool { FeatureSetupDraft.separateSetupIDs.contains(descriptor.id) }
    private var isProtected: Bool { descriptor.id == .privacyGuard }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: descriptor.systemImage)
                    .font(.system(size: 21, weight: .medium)).foregroundStyle(.purple)
                    .frame(width: 28, height: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(descriptor.title).font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(descriptor.summary).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if !needsSeparateSetup {
                    Toggle(descriptor.title, isOn: Binding(
                        get: { isSelected }, set: { store.select($0, descriptor: descriptor) }
                    ))
                    .labelsHidden().toggleStyle(.checkbox)
                    .disabled(isProtected || !store.canConfigure || (!isSelected && !store.permitsFeature(descriptor)))
                    .accessibilityIdentifier("feature-setup-toggle-\(descriptor.id.rawValue)")
                    .accessibilityHint(L10n.string("onboarding.toggle.hint", "Ändert nur den Entwurf. Übernahme erfolgt beim Abschluss."))
                }
            }
            if isProtected {
                Label(L10n.string("onboarding.privacy.preserved", "Dein bestehender Präsentationsschutz bleibt erhalten."), systemImage: "lock.shield")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if needsSeparateSetup {
                Text(L10n.string("onboarding.separate.detail", "Benötigt eine eigene Einrichtung und Freigabe. Deine bisherige Konfiguration bleibt erhalten."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !descriptor.dependencies.isEmpty {
                let names = FeatureSetupDraft.descriptors.filter { descriptor.dependencies.contains($0.id) }
                    .map(\.title).joined(separator: ", ")
                Text(L10n.format("onboarding.card.dependencies", "Benötigt: %@", names))
                    .font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if case .builtInExtension(let id) = descriptor.activationTarget, isSelected,
               let extensionDescriptor = BuiltInExtensionCatalog.descriptor(id: id) {
                Text(ExtensionCapabilityDisclosure.text(for: extensionDescriptor))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle(L10n.string("onboarding.extension.consent", "Diese Zugriffe bewusst freigeben"), isOn: Binding(
                    get: { store.draft.acceptedExtensionVersions[id.rawValue] == extensionDescriptor.schemaVersion },
                    set: { accepted in
                        store.draft.acceptedExtensionVersions[id.rawValue] = accepted ? extensionDescriptor.schemaVersion : nil
                    }
                ))
                .toggleStyle(.checkbox)
                .accessibilityIdentifier("feature-setup-consent-\(id.rawValue)")
            }
            HStack {
                Button(L10n.string("onboarding.preview", "Vorschau"), action: onPreview)
                    .buttonStyle(.plain).foregroundStyle(.purple)
                    .accessibilityLabel(L10n.format("onboarding.preview.label", "Vorschau: %@", descriptor.title))
                    .accessibilityIdentifier("feature-setup-preview-\(descriptor.id.rawValue)")
                Spacer()
                if needsSeparateSetup {
                    Button(L10n.string("onboarding.separate.open", "Einrichtung öffnen"), action: onConfigureLater)
                        .buttonStyle(.borderless).font(.caption)
                }
            }
            .font(.caption)
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(isSelected && !needsSeparateSetup ? Color.purple.opacity(0.065) : Color.secondary.opacity(0.035), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(isSelected && !needsSeparateSetup ? Color.purple.opacity(0.55) : Color.secondary.opacity(0.15), lineWidth: 1))
    }
}
