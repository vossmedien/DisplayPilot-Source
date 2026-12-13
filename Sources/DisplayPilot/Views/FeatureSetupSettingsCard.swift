import SwiftUI

struct FeatureSetupSettingsCard: View {
    let onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: L10n.string("onboarding.settings.title", "DisplayPilot einrichten"), systemImage: "wand.and.stars")
            Text(L10n.string("onboarding.settings.detail", "Entdecke die Funktionen mit Erklärungen und Vorschauen. Passe deine Auswahl im Einrichtungsassistenten jederzeit an."))
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(L10n.string("onboarding.settings.open", "Einrichtungsassistent öffnen"), action: onOpen)
                .accessibilityIdentifier("feature-setup-open")
        }
        .padding(16)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}
