import Foundation

extension DisplayHardwareStore {
    func scheduleNativeBrightnessRefresh(for display: DimmableDisplay) {
        let displayKey = Self.displayKey(for: display)
        guard hasDisplayControlAccess else { return }
        guard Self.supportsNativeBrightness(for: display) else {
            nativeBrightnessByDisplayID.removeValue(forKey: displayKey)
            return
        }

        guard nativeBrightnessRequestIDByDisplayID[displayKey] == nil,
              nativeBrightnessRefreshTasksByDisplayID[displayKey] == nil
        else {
            return
        }

        nativeBrightnessRefreshSerial &+= 1
        let refreshID = nativeBrightnessRefreshSerial
        nativeBrightnessRefreshIDByDisplayID[displayKey] = refreshID

        let brightnessService = nativeBrightnessService
        nativeBrightnessRefreshTasksByDisplayID[displayKey] = Task.detached(priority: .utility) {
            do {
                guard await self.hasDisplayControlAccess else {
                    await self.abandonNativeBrightnessRefresh(displayKey: displayKey, refreshID: refreshID)
                    return
                }
                let brightness = try await brightnessService.brightness(for: display)
                try Task.checkCancellation()
                await self.finishNativeBrightnessRefresh(
                    displayKey: displayKey,
                    refreshID: refreshID,
                    brightness: brightness
                )
            } catch is CancellationError {
                return
            } catch {
                await self.failNativeBrightnessRefresh(displayKey: displayKey, refreshID: refreshID)
            }
        }
    }

    private func finishNativeBrightnessRefresh(
        displayKey: String,
        refreshID: UInt64,
        brightness: Double
    ) {
        guard nativeBrightnessRefreshIDByDisplayID[displayKey] == refreshID else {
            return
        }

        guard hasDisplayControlAccess else {
            completeNativeBrightnessRefresh(displayKey: displayKey)
            return
        }

        completeNativeBrightnessRefresh(displayKey: displayKey)
        guard nativeBrightnessRequestIDByDisplayID[displayKey] == nil else {
            return
        }

        nativeBrightnessByDisplayID[displayKey] = min(max(brightness, 0), 1)
        invalidateCache()
    }

    private func failNativeBrightnessRefresh(displayKey: String, refreshID: UInt64) {
        guard nativeBrightnessRefreshIDByDisplayID[displayKey] == refreshID else {
            return
        }

        guard hasDisplayControlAccess else {
            completeNativeBrightnessRefresh(displayKey: displayKey)
            return
        }

        completeNativeBrightnessRefresh(displayKey: displayKey)
        guard nativeBrightnessRequestIDByDisplayID[displayKey] == nil else {
            return
        }

        nativeBrightnessByDisplayID.removeValue(forKey: displayKey)
        invalidateCache()
    }

    func completeNativeBrightnessRefresh(displayKey: String) {
        nativeBrightnessRefreshTasksByDisplayID[displayKey] = nil
        nativeBrightnessRefreshIDByDisplayID[displayKey] = nil
    }

    private func abandonNativeBrightnessRefresh(displayKey: String, refreshID: UInt64) {
        guard nativeBrightnessRefreshIDByDisplayID[displayKey] == refreshID else { return }
        completeNativeBrightnessRefresh(displayKey: displayKey)
    }

    func cancelNativeBrightnessWritesForMissingDisplays(activeKeys: Set<String>) {
        for displayKey in nativeBrightnessWriteTasksByDisplayID.keys where !activeKeys.contains(displayKey) {
            nativeBrightnessWriteTasksByDisplayID[displayKey]?.cancel()
            nativeBrightnessWriteTasksByDisplayID[displayKey] = nil
            nativeBrightnessRequestIDByDisplayID[displayKey] = nil
            nativeBrightnessRollbackValueByDisplayID.removeValue(forKey: displayKey)
        }
    }

    func cancelNativeBrightnessRefreshesForMissingDisplays(activeKeys: Set<String>) {
        for displayKey in nativeBrightnessRefreshTasksByDisplayID.keys where !activeKeys.contains(displayKey) {
            nativeBrightnessRefreshTasksByDisplayID[displayKey]?.cancel()
            completeNativeBrightnessRefresh(displayKey: displayKey)
        }
    }
}
