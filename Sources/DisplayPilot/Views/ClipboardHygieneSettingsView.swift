import SwiftUI

struct ClipboardHygieneSettingsView: View {
    @ObservedObject var settingsStore: DisplayPilotSettingsStore

    private var settings: ClipboardHygieneSettings {
        settingsStore.settings.clipboard.hygiene
    }

    private var isCleanURLFeatureEnabled: Bool {
        DisplayPilotFeatureCatalog.isEnabled(
            .clipboardCleanURL,
            settings: settingsStore.settings
        )
    }

    var body: some View {
        ClipboardSettingsPanel(
            title: L10n.string("clipboard.hygiene.title", "Clipboard-Hygiene"),
            systemImage: "sparkles.rectangle.stack"
        ) {
            Toggle(
                L10n.string("clipboard.hygiene.autoClear.enabled", "System-Zwischenablage automatisch leeren"),
                isOn: binding(\.isTimedAutoClearEnabled)
            )
            .toggleStyle(.switch)
            .accessibilityIdentifier("clipboard-hygiene-auto-clear")

            if settings.isTimedAutoClearEnabled {
                Picker(
                    L10n.string("clipboard.hygiene.autoClear.delay", "Leeren nach"),
                    selection: binding(\.autoClearDelaySeconds)
                ) {
                    delayOptions
                }
                Toggle(
                    L10n.string(
                        "clipboard.hygiene.autoClear.sensitive",
                        "Erkannte Secrets früher aus dem System-Pasteboard entfernen"
                    ),
                    isOn: binding(\.usesSensitiveContentDelay)
                )
                if settings.usesSensitiveContentDelay {
                    Picker(
                        L10n.string("clipboard.hygiene.autoClear.sensitiveDelay", "Secrets leeren nach"),
                        selection: binding(\.sensitiveContentDelaySeconds)
                    ) {
                        ForEach([5.0, 10, 15, 30, 60], id: \.self) { seconds in
                            Text(delayTitle(seconds)).tag(seconds)
                        }
                    }
                }
            }

            Toggle(
                L10n.string("clipboard.hygiene.autoClear.lock", "Beim Sperren der Sitzung leeren"),
                isOn: binding(\.clearsOnSessionLock)
            )
            .accessibilityIdentifier("clipboard-hygiene-clear-on-lock")
            Toggle(
                L10n.string("clipboard.hygiene.autoClear.sleep", "Vor dem Ruhezustand leeren"),
                isOn: binding(\.clearsOnSleep)
            )
            .accessibilityIdentifier("clipboard-hygiene-clear-on-sleep")

            Text(L10n.string(
                "clipboard.hygiene.autoClear.scope",
                "Es wird nur die aktuelle macOS-Zwischenablage geleert. Verlauf, Pins, Snippets und der geschützte Vault bleiben unverändert. Neue Inhalte werden vor einem geplanten Löschen immer erneut geprüft."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("clipboard-hygiene-settings")

            Divider()

            Toggle(
                L10n.string("clipboard.hygiene.cleanURL.automatic", "Tracking-Parameter beim Kopieren automatisch entfernen"),
                isOn: binding(\.automaticallyCleansURLs)
            )
            .toggleStyle(.switch)
            .disabled(!isCleanURLFeatureEnabled)
            .accessibilityIdentifier("clipboard-hygiene-clean-url-automatic")
            .id(DisplayPilotFeatureID.clipboardCleanURL.rawValue)

            LabeledContent(L10n.string("clipboard.hygiene.cleanURL.exceptions", "Domain-Ausnahmen")) {
                TextField(
                    L10n.string("clipboard.hygiene.cleanURL.exceptions.placeholder", "beispiel.de, shop.example"),
                    text: excludedDomainsBinding
                )
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 360)
                .accessibilityIdentifier("clipboard-hygiene-clean-url-exclusions")
            }
            .disabled(!isCleanURLFeatureEnabled)

            Text(L10n.string(
                "clipboard.hygiene.cleanURL.detail",
                "Clean URL arbeitet vollständig lokal. Pfad, Fragment und Parameterreihenfolge bleiben erhalten; signierte, Login-, Session- und Checkout-Links werden vorsichtshalber nicht verändert. Die manuelle Aktion ist auch ohne Automatik verfügbar."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var delayOptions: some View {
        ForEach([15.0, 30, 60, 120, 300, 900, 1_800, 3_600, 86_400], id: \.self) { seconds in
            Text(delayTitle(seconds)).tag(seconds)
        }
    }

    private func delayTitle(_ seconds: Double) -> String {
        let value = Int(seconds)
        if value < 60 {
            return L10n.plural(
                "clipboard.hygiene.delay.seconds",
                count: value,
                zero: "Sofort",
                one: "1 Sekunde",
                other: "%d Sekunden"
            )
        }
        if value < 3_600 {
            let minutes = value / 60
            return L10n.plural(
                "clipboard.hygiene.delay.minutes",
                count: minutes,
                zero: "Sofort",
                one: "1 Minute",
                other: "%d Minuten"
            )
        }
        let hours = value / 3_600
        return L10n.plural(
            "clipboard.hygiene.delay.hours",
            count: hours,
            zero: "Sofort",
            one: "1 Stunde",
            other: "%d Stunden"
        )
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<ClipboardHygieneSettings, Value>) -> Binding<Value> {
        Binding(
            get: { settingsStore.settings.clipboard.hygiene[keyPath: keyPath] },
            set: { value in
                settingsStore.updateClipboardSettings { $0.hygiene[keyPath: keyPath] = value }
            }
        )
    }

    private var excludedDomainsBinding: Binding<String> {
        Binding(
            get: { settings.cleanURLExcludedDomains.joined(separator: ", ") },
            set: { value in
                let domains = value
                    .split(whereSeparator: { $0 == "," || $0 == ";" || $0.isWhitespace })
                    .map(String.init)
                settingsStore.updateClipboardSettings { $0.hygiene.cleanURLExcludedDomains = domains }
            }
        )
    }
}
