import SwiftUI

struct WindowCustomSnapPresetControls: View {
    @ObservedObject var windowLayoutStore: WindowLayoutStore
    @ObservedObject var automationStore: AutomationStore
    let isTargetAvailable: Bool
    let allowsWindowManagementActions: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.string("windows.customSnap.title", "Eigene Positionen"))
                    .font(.caption.weight(.semibold))

                Spacer()

                if allowsWindowManagementActions {
                    Button {
                        windowLayoutStore.captureFocusedWindowSnapPreset()
                    } label: {
                        Label(L10n.string("windows.customSnap.capture", "Aktuelle Position speichern"), systemImage: "plus")
                    }
                    .buttonStyle(.glass)
                    .disabled(windowLayoutStore.isWorking || !isTargetAvailable)
                    .help(captureHelp)
                }
            }

            if windowLayoutStore.customSnapPresets.isEmpty {
                Text(L10n.string(
                    "windows.customSnap.empty",
                    "Noch keine eigenen Positionen gespeichert."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(windowLayoutStore.customSnapPresets) { preset in
                        WindowCustomSnapPresetRow(
                            preset: preset,
                            windowLayoutStore: windowLayoutStore,
                            automationStore: automationStore,
                            isTargetAvailable: isTargetAvailable,
                            allowsWindowManagementActions: allowsWindowManagementActions
                        )
                    }
                }
            }
        }
    }

    private var captureHelp: String {
        let isAtLimit = windowLayoutStore.customSnapPresets.count >= WindowManagementSettings.maximumCustomSnapPresetCount
        return L10n.string(
            isAtLimit ? "windows.customSnap.capture.replaceOldest.help" : "windows.customSnap.capture.help",
            isAtLimit
                ? "Speichert die aktuelle Position. Das Limit ist erreicht, deshalb ersetzt die neue Position die älteste gespeicherte Position."
                : "Speichert die aktuelle Position des fokussierten Fensters relativ zum aktuellen Display."
        )
    }
}

private struct WindowCustomSnapPresetRow: View {
    let preset: WindowSnapPreset
    @ObservedObject var windowLayoutStore: WindowLayoutStore
    @ObservedObject var automationStore: AutomationStore
    let isTargetAvailable: Bool
    let allowsWindowManagementActions: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 9) {
            WindowSnapPresetPreview(preset: preset)
                .frame(width: 54)
                .help(preset.accessibilitySummary)

            VStack(alignment: .leading, spacing: 4) {
                TextField(
                    L10n.string("windows.customSnap.name", "Name"),
                    text: Binding(
                        get: { preset.displayName },
                        set: { windowLayoutStore.renameCustomSnapPreset(preset, name: $0) }
                    )
                )
                .textFieldStyle(.roundedBorder)

                HStack(spacing: 6) {
                    Label(preset.placementSummary, systemImage: "rectangle.on.rectangle")
                    Text(preset.sizeSummary)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            if allowsWindowManagementActions {
                Button {
                    Task { _ = await windowLayoutStore.applyCustomSnapPresetAwaitingCompletion(preset) }
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .frame(width: 22, height: 20)
                }
                .buttonStyle(.glass)
                .disabled(windowLayoutStore.isWorking || !isTargetAvailable)
                .help(L10n.string("windows.customSnap.apply.help", "Auf fokussiertes Fenster anwenden."))
            }

            Button {
                automationStore.addWindowSnapPresetShortcutTemplate(for: preset)
            } label: {
                Image(systemName: "keyboard.badge.plus")
                    .frame(width: 22, height: 20)
            }
            .buttonStyle(.glass)
            .help(L10n.string("windows.customSnap.shortcut.help", "Shortcut-Automation für diese Position erstellen."))

            Button(role: .destructive) {
                windowLayoutStore.removeCustomSnapPreset(preset)
            } label: {
                Image(systemName: "trash")
                    .frame(width: 22, height: 20)
            }
            .buttonStyle(.glass)
            .disabled(windowLayoutStore.isWorking)
            .help(L10n.string("windows.customSnap.remove.help", "Eigene Position entfernen."))
        }
        .padding(7)
        .background(rowFill, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(Color.primary.opacity(isHovered ? 0.20 : 0.08), lineWidth: 1)
        }
        .onHover { isHovered = $0 }
        .displayPilotAnimation(.snappy(duration: 0.14), value: isHovered)
    }

    private var rowFill: some ShapeStyle {
        isHovered ? AnyShapeStyle(Color.primary.opacity(0.05)) : AnyShapeStyle(.thinMaterial)
    }
}
