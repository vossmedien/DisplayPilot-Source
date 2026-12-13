import SwiftUI

struct FinderCutPasteSettingsView: View {
    @Environment(\.featureCenterTextSize) private var featureCenterTextSize
    @ObservedObject var store: ExtensionPlatformStore
    let runtimeState: DisplayPilotExtensionRuntimeState

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Divider()
            Label(
                L10n.string(
                    "extension.finderCutPaste.safety",
                    "Die Dateien werden erst beim Einfügen bewegt. Finder führt die Dateioperation aus."
                ),
                systemImage: "checkmark.shield"
            )
            .fixedSize(horizontal: false, vertical: true)
            Text(L10n.string(
                "extension.finderCutPaste.scope",
                "Die Tastenkürzel werden nur im Finder umgeschrieben. Dateinamen, Suchfelder und andere Apps bleiben unverändert."
            ))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            if case .failed(let code) = runtimeState, code == "command-x-running" {
                StatusMessageView(
                    message: L10n.string(
                        "extension.finderCutPaste.conflict",
                        "Command X läuft bereits. Beende Command X über dessen Menü und prüfe danach erneut."
                    ),
                    style: .warning
                )
                Button(L10n.string("extension.finderCutPaste.retry", "Erneut prüfen")) {
                    Task { await store.reconcile() }
                }
                .controlSize(featureCenterTextSize.usesStackedControls ? .regular : .small)
            }
        }
        .featureCenterFont(.subheadline)
    }
}
