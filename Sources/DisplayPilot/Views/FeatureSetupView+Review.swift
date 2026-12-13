import SwiftUI

extension FeatureSetupView {
    var permissionsPage: some View {
        VStack(alignment: .leading, spacing: 18) {
            FeatureSetupIllustration(page: .permissions)
            if store.draft.requiredPermissions.isEmpty {
                Label(L10n.string("onboarding.permissions.none", "Für deine Auswahl sind jetzt keine zusätzlichen macOS-Freigaben erforderlich."), systemImage: "checkmark.shield")
                    .foregroundStyle(.green)
            }
            ForEach(store.draft.requiredPermissions, id: \.self) { kind in
                permissionRow(kind)
            }
            if !store.draft.requiredPermissions.isEmpty {
                Button(L10n.string("onboarding.permissions.review", "Freigaben schrittweise prüfen")) {
                    showsPermissionWizard = true
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("feature-setup-permissions-open")
            }
            Label(L10n.string("onboarding.permissions.optional", "Optionale Vorschauen, Mikrofon, Kamera, Recorder-Spuren und Netzwerkzugriff werden erst bei der jeweiligen Aktion freigegeben. Hier startet keine Aufnahme."), systemImage: "hand.raised")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    var summaryPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            FeatureSetupIllustration(page: .summary)
            Label(L10n.format("onboarding.summary.count", "%d Funktionen ausgewählt", store.draft.selectedDescriptors.count), systemImage: "checkmark.circle.fill")
                .font(.headline).foregroundStyle(.purple)
                .accessibilityIdentifier("feature-setup-summary")
            if !store.draft.consentIsComplete {
                StatusMessageView(message: L10n.string("onboarding.summary.consent", "Bestätige vor der Übernahme die Clipboard-Hinweise und die Zugriffe ausgewählter Erweiterungen auf den jeweiligen Seiten."), style: .warning)
            }
            ForEach(FeatureSetupPage.allCases.filter { [.displays, .windows, .clipboard, .tools].contains($0) }) { page in
                let features = store.draft.selectedDescriptors.filter { FeatureSetupPage.containing($0) == page }
                if !features.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(page.title).font(.headline)
                        ForEach(features) { descriptor in
                            HStack(alignment: .top) {
                                Label(descriptor.title, systemImage: descriptor.systemImage)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 10)
                                if !store.permitsFeature(descriptor) {
                                    Image(systemName: "lock.fill").foregroundStyle(.orange)
                                        .accessibilityLabel(L10n.string("onboarding.access.required", "Zum Übernehmen der Einrichtung wird aktiver Produktzugriff benötigt."))
                                }
                            }
                        }
                        Button(L10n.string("onboarding.summary.edit", "Auswahl ändern")) { store.move(to: page) }
                            .buttonStyle(.borderless).font(.caption)
                    }
                    .padding(16)
                    .background(Color.secondary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
                }
            }
            let pending = store.draft.requiredPermissions.filter { kind in
                permissionStore.items.first { $0.kind == kind }?.state != .granted
            }
            if !pending.isEmpty {
                Text(L10n.format("onboarding.summary.permissions", "Noch einzurichten: %@. Du kannst trotzdem abschließen; diese Funktionen benötigen die Freigabe vor ihrer Verwendung.", pending.map(\.title).joined(separator: ", ")))
                    .font(.callout).foregroundStyle(.secondary)
                Button(L10n.string("onboarding.permissions.review", "Freigaben schrittweise prüfen")) { store.move(to: .permissions) }
            }
            Text(L10n.string("onboarding.summary.separate", "Sync, eigene Clipboard-Skripte und Agentenzugriff bleiben bei ihrer bisherigen Konfiguration. Neue Verbindungen richtest du bewusst in den Clipboard-Einstellungen ein."))
                .font(.caption).foregroundStyle(.secondary)
            Label(L10n.string("onboarding.summary.login", "Den automatischen Start beim Anmelden kannst du anschließend unter Allgemein aktivieren."), systemImage: "person.crop.circle")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func permissionRow(_ kind: PermissionKind) -> some View {
        let state = permissionStore.items.first { $0.kind == kind }?.state ?? .unknown
        let names = store.draft.selectedDescriptors.filter { descriptor in
            descriptor.permissions.contains { $0.kind == kind && $0.scope == .required }
        }.map(\.title).joined(separator: ", ")
        return HStack(alignment: .top, spacing: 14) {
            Image(systemName: state == .granted ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundStyle(state == .granted ? .green : .orange).font(.title2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(kind.title).font(.headline)
                Text(names).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
            Text(state.title).font(.caption.weight(.medium))
                .foregroundStyle(state == .granted ? .green : .orange)
        }
        .padding(16)
        .background(Color.secondary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
    }
}
