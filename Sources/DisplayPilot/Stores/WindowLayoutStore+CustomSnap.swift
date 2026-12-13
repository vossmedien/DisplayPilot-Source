import Foundation

extension WindowLayoutStore {
    func customSnapPreset(withID id: String?) -> WindowSnapPreset? {
        guard let id else {
            return nil
        }

        return customSnapPresets.first { $0.id == id }
    }

    func captureFocusedWindowSnapPreset(named name: String? = nil) {
        guard requireWindowManagementActionAccess() else {
            return
        }
        beginWork()

        do {
            let presetName = normalizedPresetName(name)
            guard let preset = try service.captureFocusedWindowSnapPreset(named: presetName) else {
                lastMessage = L10n.string("windows.snap.none", "Kein fokussiertes Fenster gefunden.")
                isWorking = false
                return
            }

            customSnapPresets.append(preset.normalized())
            persistCustomSnapPresets()
            lastMessage = L10n.format("windows.customSnap.captured", "Fensterposition gespeichert: %@.", preset.displayName)
        } catch {
            lastError = error.localizedDescription
        }

        isWorking = false
    }

    func applyCustomSnapPreset(_ preset: WindowSnapPreset) {
        guard requireWindowManagementActionAccess() else {
            return
        }
        beginWork()
        defer { refreshUndoState() }

        do {
            let result = try service.applyFocusedWindowSnapPreset(preset)
            if result.didApply {
                lastMessage = result.message
            } else {
                lastError = WindowRecoveryError.geometryNotApplied.localizedDescription
            }
        } catch {
            lastError = error.localizedDescription
        }

        isWorking = false
    }

    func removeCustomSnapPreset(_ preset: WindowSnapPreset) {
        customSnapPresets.removeAll { $0.id == preset.id }
        persistCustomSnapPresets()
        lastMessage = L10n.format("windows.customSnap.removed", "%@ entfernt.", preset.displayName)
    }

    func renameCustomSnapPreset(_ preset: WindowSnapPreset, name: String) {
        guard let index = customSnapPresets.firstIndex(where: { $0.id == preset.id }) else {
            return
        }

        customSnapPresets[index].name = name
        persistCustomSnapPresets()
    }

    private func normalizedPresetName(_ name: String?) -> String {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmed.isEmpty {
            return trimmed
        }

        return L10n.format("windows.customSnap.defaultName", "Position %d", customSnapPresets.count + 1)
    }

    private func persistCustomSnapPresets() {
        var settings = settingsStore.settings.windowManagement
        settings.customSnapPresets = customSnapPresets
        settingsStore.setWindowManagementSettings(settings)
        customSnapPresets = settingsStore.settings.windowManagement.customSnapPresets
    }
}
