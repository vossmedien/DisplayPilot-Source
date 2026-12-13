import SwiftUI

extension DiagnosticsReportSettingsSection {
    var backupSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(L10n.string("backup.title", "Backup & Wiederherstellung"), systemImage: "externaldrive.badge.timemachine")
                    .font(.subheadline.weight(.semibold))

                Spacer()

                Button {
                    exportBackup()
                } label: {
                    Label(L10n.string("backup.export", "Backup sichern"), systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.glass)
                .disabled(isHandlingBackup)

                Button {
                    importBackup()
                } label: {
                    Label(L10n.string("backup.import", "Backup laden"), systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.glass)
                .disabled(isHandlingBackup)
            }

            Text(L10n.string(
                "backup.detail",
                "Sichert portable Konfiguration wie Workspaces, Input-Routing, Fensterlayouts, Automationen, Shortcuts, Skalierung und Helligkeit. webOS-Keys, IPs und MAC-Adressen bleiben auf diesem Mac."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    func exportBackup() {
        guard !isHandlingBackup else {
            return
        }

        isHandlingBackup = true
        defer {
            isHandlingBackup = false
        }

        guard let url = backupPanelService.exportURL() else {
            return
        }

        do {
            try backupFileService.export(settings: settingsStore.settings, to: url)
            lastMessage = L10n.format(
                "backup.exported",
                "Backup wurde gesichert: %@",
                url.lastPathComponent
            )
            lastError = nil
        } catch {
            lastError = L10n.format(
                "backup.export.failed",
                "Backup konnte nicht gesichert werden: %@",
                error.localizedDescription
            )
            lastMessage = nil
        }
    }

    func importBackup() {
        guard !isHandlingBackup else {
            return
        }

        isHandlingBackup = true
        defer {
            isHandlingBackup = false
        }

        guard let url = backupPanelService.importURL() else {
            return
        }

        do {
            let backup = try backupFileService.importSettings(from: url)
            settingsStore.applyBackupSettings(backup)
            reloadRuntimeStoresAfterBackupImport()
            generateReport()

            if let alwaysAwakeError = alwaysAwakeStore.lastError {
                lastMessage = nil
                lastError = L10n.format(
                    "backup.imported.withAlwaysAwakeError",
                    "Backup wurde geladen, aber Always Awake konnte nicht aktiviert werden: %@",
                    alwaysAwakeError
                )
            } else {
                lastMessage = L10n.format(
                    "backup.imported",
                    "Backup wurde geladen: %@",
                    url.lastPathComponent
                )
                lastError = nil
            }
        } catch {
            lastError = L10n.format(
                "backup.import.failed",
                "Backup konnte nicht geladen werden: %@",
                error.localizedDescription
            )
            lastMessage = nil
        }
    }

    func reloadRuntimeStoresAfterBackupImport() {
        hotKeyStore.reloadFromSettings()
        displayNameStore.reloadFromSettings()
        inputSwitchStore.reloadFromSettings()
        workspaceProfileStore.reloadFromSettings()
        windowLayoutStore.reloadFromSettings()
        automationStore.reloadFromSettings()
        alwaysAwakeStore.reloadFromSettings()
        dimmingStore.reloadFromSettings()
        scalingStore.invalidateCache()
        scalingStore.refresh(displays: dimmingStore.displays, force: true)
        hardwareStore.refresh(
            displays: dimmingStore.displays,
            scalingStore: scalingStore,
            inputSwitchStore: inputSwitchStore,
            force: true
        )
    }
}
