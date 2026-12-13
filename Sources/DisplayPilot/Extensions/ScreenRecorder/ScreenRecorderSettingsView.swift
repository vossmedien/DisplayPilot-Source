import SwiftUI

struct ScreenRecorderSettingsView: View {
    @Environment(\.featureCenterTextSize) private var featureCenterTextSize
    @ObservedObject var store: ExtensionPlatformStore

    var body: some View {
        let actionLayout = featureCenterTextSize.usesStackedControls
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout())
        VStack(alignment: .leading, spacing: 10) {
            Label(
                L10n.string("recorder.settings.local.title", "Lokales Projektformat mit optionalen Diensten"),
                systemImage: "internaldrive"
            )
            .featureCenterFont(.subheadline, weight: .semibold)
            .fixedSize(horizontal: false, vertical: true)

            Text(L10n.string(
                "recorder.settings.local.detail",
                "Aufnahmen und Rohmedien bleiben lokal. Mikrofon, Kamera, Eingabehilfen, KI-Anbieter und Video-Hub werden nur bei aktivierter Funktion verwendet. Anbieter-Schlüssel liegen ausschließlich im macOS-Schlüsselbund."
            ))
            .featureCenterFont(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            actionLayout {
                Label(L10n.string("recorder.settings.permission.required", "Für neue Aufnahmen: Bildschirmaufnahme"), systemImage: "checkmark.shield")
                    .fixedSize(horizontal: false, vertical: true)
                if !featureCenterTextSize.usesStackedControls { Spacer() }
                Button {
                    store.execute(
                        extensionID: .screenRecorder,
                        commandID: .openRecorder,
                        source: .settings
                    )
                } label: {
                    Label(L10n.string("recorder.settings.open", "Recorder öffnen"), systemImage: "arrow.up.forward.app")
                }
                .disabled(store.runtimeStates[.screenRecorder] != .active)
            }
            .featureCenterFont(.caption)
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
