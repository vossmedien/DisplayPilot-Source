import Foundation

#if canImport(Sparkle)
import Sparkle

@MainActor
final class SparkleUpdateProvider: UpdateProviding {
    private var controller: SPUStandardUpdaterController?

    func checkForUpdates() {
        let controller = installControllerIfNeeded()
        guard !controller.updater.sessionInProgress else { return }
        controller.checkForUpdates(nil)
    }

    /// Sparkle has no public cancel API. Releasing the standard controller
    /// releases SPUUpdater, whose deinitializer invalidates the timer and aborts
    /// the active driver. The next explicit check creates a fresh updater.
    func cancelForSessionSecurity() {
        controller = nil
    }

    private func installControllerIfNeeded() -> SPUStandardUpdaterController {
        if let controller { return controller }
        let controller = SPUStandardUpdaterController(
            startingUpdater: false,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        controller.updater.sendsSystemProfile = false
        controller.updater.automaticallyChecksForUpdates = false
        controller.startUpdater()
        self.controller = controller
        return controller
    }
}
#endif
