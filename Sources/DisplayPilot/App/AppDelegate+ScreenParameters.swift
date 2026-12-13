import AppKit

extension AppDelegate {
    /// Brightness-only notifications refresh just the native brightness cache,
    /// coalesced, so an enabled adaptive sync still follows Control Center.
    func scheduleBrightnessSourceRefresh() {
        brightnessSourceRefreshTask?.cancel()
        brightnessSourceRefreshTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self, !Task.isCancelled, let dimmingStore = self.dimmingStore else { return }
            self.hardwareStore.refreshNativeBrightness(for: dimmingStore.displays)
            self.container.adaptiveDisplayStore.followSourceIfChanged()
        }
    }

    static func currentScreenConfigurationSignature() -> String {
        NSScreen.screens.map { screen in
            let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
            let mode = CGDisplayCopyDisplayMode(displayID)
            let modeKey = mode.map { "\($0.pixelWidth)x\($0.pixelHeight)@\($0.refreshRate)#\($0.ioDisplayModeID)" } ?? "-"
            return "\(displayID):\(NSStringFromRect(screen.frame)):\(screen.backingScaleFactor):\(modeKey)"
        }
        .joined(separator: "|")
    }
}
