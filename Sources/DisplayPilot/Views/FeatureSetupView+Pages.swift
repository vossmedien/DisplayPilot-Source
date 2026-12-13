import SwiftUI

extension FeatureSetupView {
    @ViewBuilder
    var pageContent: some View {
        if !store.canConfigure {
            StatusMessageView(message: L10n.string("onboarding.access.required", "Zum Übernehmen der Einrichtung wird aktiver Produktzugriff benötigt."), style: .warning)
            Button(L10n.string("onboarding.access.open", "Produktzugriff prüfen")) { onOpenSettings(.license) }
        }
        if let message = store.lastError { StatusMessageView(message: message, style: .error) }
        switch store.draft.page {
        case .welcome: welcomePage
        case .displays, .windows, .clipboard, .tools: featurePage
        case .permissions: permissionsPage
        case .summary: summaryPage
        }
    }

    @ViewBuilder private var welcomePage: some View {
        FeatureSetupIllustration(page: .welcome)
        VStack(alignment: .leading, spacing: 14) {
            Label(L10n.string("onboarding.welcome.choice", "So viel wie du brauchst"), systemImage: "checkmark.circle")
                .font(.headline)
            Text(L10n.string("onboarding.welcome.basis", "Für den Anfang reichen Display-Steuerung, Befehlspalette und Präsentationsschutz. Weitere Werkzeuge schaltest du nach Bedarf dazu."))
                .foregroundStyle(.secondary)
            Button(L10n.string("onboarding.welcome.recommended", "Mit der Basis-Auswahl starten")) {
                store.draft.useRecommendedSelection()
                store.move(to: .displays)
            }
            .accessibilityIdentifier("feature-setup-recommended")
            Label(L10n.string("onboarding.welcome.draft", "Bis zum Abschluss bleibt deine Auswahl ein Entwurf."), systemImage: "pencil.and.list.clipboard")
                .font(.callout).foregroundStyle(.secondary)
            Label(L10n.string("onboarding.welcome.menubar", "Öffne DisplayPilot später über das Display-Symbol in der Menüleiste."), systemImage: "menubar.rectangle")
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding(20)
        .background(.quaternary.opacity(0.3), in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder private var featurePage: some View {
        FeatureSetupIllustration(page: store.draft.page)
        Text(L10n.string("onboarding.dependencies.hint", "Benötigte Grundlagen werden mit ausgewählt. Wenn du eine Grundlage abwählst, werden ihre abhängigen Funktionen ebenfalls abgewählt."))
            .font(.caption).foregroundStyle(.secondary)
        Label(store.selectionNotice ?? L10n.string("onboarding.welcome.draft", "Bis zum Abschluss bleibt deine Auswahl ein Entwurf."), systemImage: "info.circle")
            .font(.callout).foregroundStyle(.purple)
            .accessibilityIdentifier("feature-setup-dependency-notice")
        if store.draft.page == .clipboard {
            clipboardConsent
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 12)], alignment: .leading, spacing: 12) {
            ForEach(FeatureSetupDraft.descriptors.filter { FeatureSetupPage.containing($0) == store.draft.page }) { descriptor in
                FeatureSetupCard(
                    descriptor: descriptor, store: store,
                    onPreview: { previewFeature = descriptor },
                    onConfigureLater: { onOpenSettings(descriptor.settingsSection) }
                )
            }
        }
    }

    private var clipboardConsent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(L10n.string("onboarding.clipboard.privacy.title", "Deine Zwischenablage ist privat"), systemImage: "lock.shield")
                .font(.headline)
            Text(L10n.string("onboarding.clipboard.privacy.detail", "Mit aktiviertem Verlauf speichert DisplayPilot unterstützte Kopien lokal und verschlüsselt. Die Aufbewahrung beträgt standardmäßig 30 Tage; angeheftete Inhalte und Snippets bleiben erhalten. Geheimniserkennung ist kein vollständiger Schutz: Du kannst sensible Apps ausschließen. Sync und Agentenzugriff werden separat eingerichtet."))
                .font(.callout).foregroundStyle(.secondary)
            Toggle(L10n.string("onboarding.clipboard.consent", "Ich möchte den lokalen Clipboard-Verlauf verwenden und habe diese Hinweise gelesen."), isOn: $store.draft.clipboardConsent)
                .toggleStyle(.checkbox)
                .disabled(store.settingsStore.settings.clipboard.hasAcceptedPrivacyDisclosure)
                .accessibilityIdentifier("feature-setup-clipboard-consent")
        }
        .padding(18)
        .background(.purple.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
    }
}
