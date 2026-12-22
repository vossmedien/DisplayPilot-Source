import SwiftUI

/// Scene section: app volumes the scene sets when it is applied.
struct WorkspaceSceneAppVolumeEditor: View {
    @Binding var commands: [AppVolumeAutomationCommand]?

    private var list: [AppVolumeAutomationCommand] { commands ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.string("workspace.scene.appVolume", "App-Lautstärken"))
                .font(.subheadline.weight(.semibold))
            if AppVolumeStore.shared?.isAvailable != true {
                Text(L10n.string("appVolume.disabled", "Lautstärke pro App ist ausgeschaltet."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(Array(list.enumerated()), id: \.offset) { index, command in
                HStack(alignment: .top) {
                    AppVolumeCommandEditor(command: command) { update(index, $0) }
                    Button(role: .destructive) { remove(index) } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(L10n.format("workspace.scene.appVolume.remove", "%@ entfernen", command.summary))
                }
                .padding(8)
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
            }
            HStack {
                Button {
                    commands = list + [.placeholder]
                } label: {
                    Label(L10n.string("workspace.scene.appVolume.add", "App-Lautstärke hinzufügen"), systemImage: "plus")
                }
                Button(L10n.string("workspace.scene.appVolume.capture", "Aktuelle Pegel übernehmen")) { captureCurrent() }
                    .disabled(AppVolumeStore.shared?.settings.byBundleIdentifier.values.contains(where: \.isAdjusted) != true)
                    .help(L10n.string(
                        "workspace.scene.appVolume.capture.help",
                        "Übernimmt alle derzeit angepassten App-Lautstärken in diese Szene."
                    ))
            }
            .controlSize(.small)
        }
    }

    private func update(_ index: Int, _ command: AppVolumeAutomationCommand) {
        var next = list
        guard next.indices.contains(index) else { return }
        next[index] = command
        commands = next
    }

    private func remove(_ index: Int) {
        var next = list
        guard next.indices.contains(index) else { return }
        next.remove(at: index)
        commands = next.isEmpty ? nil : next
    }

    private func captureCurrent() {
        guard let settings = AppVolumeStore.shared?.settings else { return }
        let captured = settings.byBundleIdentifier
            .filter { $0.value.isAdjusted }
            .sorted { $0.value.name.localizedStandardCompare($1.value.name) == .orderedAscending }
            .map { bundle, setting in
                AppVolumeAutomationCommand(
                    bundleIdentifier: bundle, appName: setting.name,
                    mode: setting.isMuted ? .mute : .setLevel, level: setting.level
                )
            }
        commands = captured.isEmpty ? nil : captured
    }
}
