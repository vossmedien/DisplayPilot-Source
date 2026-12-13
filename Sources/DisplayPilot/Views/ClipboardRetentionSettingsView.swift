import SwiftUI

struct ClipboardRetentionSettingsView: View {
    @ObservedObject var settingsStore: DisplayPilotSettingsStore

    private var settings: ClipboardSettings { settingsStore.settings.clipboard }

    var body: some View {
        ClipboardSettingsPanel(
            title: L10n.string("clipboard.settings.storage.title", "Aufbewahrung"),
            systemImage: "internaldrive"
        ) {
            Picker(
                L10n.string("clipboard.settings.retention", "Verlauf behalten"),
                selection: settingBinding(\.retention)
            ) {
                ForEach(ClipboardRetentionPolicy.allCases) { period in
                    Text(retentionTitle(period)).tag(period)
                }
            }
            LabeledContent(
                L10n.string("clipboard.settings.storage.limit", "Speicherlimit"),
                value: ByteCountFormatter.string(fromByteCount: settings.maximumStorageBytes, countStyle: .file)
            )
            Text(L10n.string(
                "clipboard.settings.storage.detail",
                "Angeheftete Einträge bleiben erhalten. Ältere, nicht angeheftete Einträge werden zuerst entfernt."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func settingBinding<Value>(_ keyPath: WritableKeyPath<ClipboardSettings, Value>) -> Binding<Value> {
        Binding(
            get: { settingsStore.settings.clipboard[keyPath: keyPath] },
            set: { value in settingsStore.updateClipboardSettings { $0[keyPath: keyPath] = value } }
        )
    }

    private func retentionTitle(_ period: ClipboardRetentionPolicy) -> String {
        switch period {
        case .oneDay: L10n.string("clipboard.retention.oneDay", "1 Tag")
        case .oneWeek: L10n.string("clipboard.retention.oneWeek", "1 Woche")
        case .oneMonth: L10n.string("clipboard.retention.oneMonth", "1 Monat")
        case .threeMonths: L10n.string("clipboard.retention.threeMonths", "3 Monate")
        case .oneYear: L10n.string("clipboard.retention.oneYear", "1 Jahr")
        case .forever: L10n.string("clipboard.retention.forever", "Unbegrenzt")
        }
    }
}
