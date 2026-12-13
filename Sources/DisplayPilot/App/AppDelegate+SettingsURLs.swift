import AppKit
import Combine

@MainActor
extension AppDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        guard !rejectedDuplicateLaunch,
              let scheme = SettingsURLNavigation.scheme(for: DistributionProfile.current.flavor),
              let section = SettingsURLNavigation.section(for: urls, expectedScheme: scheme)
        else { return }

        if statusBarController != nil {
            showSettingsURL(section)
            return
        }

        // AppKit may deliver the initial URL before didFinishLaunching. Wait
        // for the normal launch and its single-instance decision to finish.
        NotificationCenter.default.publisher(
            for: NSApplication.didFinishLaunchingNotification,
            object: application
        )
        .prefix(1)
        .sink { [weak self] _ in
            DispatchQueue.main.async { [weak self] in
                self?.showSettingsURL(section)
            }
        }
        .store(in: &cancellables)
    }

    private func showSettingsURL(_ section: SettingsSection) {
        guard !rejectedDuplicateLaunch, statusBarController != nil else { return }
        // This controller applies the existing cold/warm navigation and
        // product gates; URL handling cannot start any feature operation.
        container.settingsWindowController.show(section: section)
    }
}
