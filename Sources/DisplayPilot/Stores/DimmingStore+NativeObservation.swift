import Combine
import Foundation

@MainActor
extension DimmingStore {
    func observeNativeBrightnessChanges() {
        hardwareStore.$nativeBrightnessByDisplayID
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshNativeCursorShields()
                }
            }
            .store(in: &cancellables)
    }

    func observeNativeBrightnessWriteStatuses() {
        hardwareStore.$controlWriteStatusByID
            .dropFirst()
            .sink { [weak self] statuses in
                Task { @MainActor [weak self] in
                    self?.reconcileNativeBrightnessWriteStatuses(statuses)
                }
            }
            .store(in: &cancellables)
    }

    private func reconcileNativeBrightnessWriteStatuses(
        _ statuses: [String: HardwareControlWriteStatus]
    ) {
        for (controlID, rollback) in Array(pendingVisualBrightnessRollbackByControlID) {
            let status = statuses[controlID]
            guard status?.isWorking != true else { continue }
            guard !rollback.awaitsCompletion else { continue }
            if status == nil || status?.error != nil {
                restorePendingVisualBrightnessValue(
                    controlID: controlID,
                    ownedBy: rollback.requestID
                )
            } else {
                removePendingVisualBrightnessRollback(
                    controlID: controlID,
                    ownedBy: rollback.requestID
                )
            }
            if brightnessRequestIDByDisplayID[rollback.displayID] == rollback.requestID {
                brightnessRequestIDByDisplayID.removeValue(forKey: rollback.displayID)
            }
        }
    }

    func refreshNativeCursorShields() {
        guard !suppressesVisualOverlaysForUIQA, hasDisplayControlAccess else {
            for display in displays {
                service.applyVisualBrightness(1.0, to: display.id)
            }
            return
        }
        for display in displays where DisplayHardwareStore.supportsNativeBrightness(for: display) {
            service.applyVisualBrightness(
                Self.cursorShieldBrightness(for: hardwareStore.nativeBrightness(for: display)),
                to: display.id
            )
        }
    }

    static func cursorShieldBrightness(for hardwareBrightness: Double?) -> Double {
        guard let hardwareBrightness, hardwareBrightness <= 0.0001 else {
            return 1.0
        }
        return 0.0
    }
}
