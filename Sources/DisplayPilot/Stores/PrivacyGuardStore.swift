import Combine
import Foundation

@MainActor
final class PrivacyGuardStore: ObservableObject {
    @Published private(set) var settings: PrivacyGuardSettings

    private let settingsStore: DisplayPilotSettingsStore
    private var settingsCancellable: AnyCancellable?
    private var expirationTask: Task<Void, Never>?

    init(settingsStore: DisplayPilotSettingsStore = .shared) {
        self.settingsStore = settingsStore
        self.settings = settingsStore.settings.privacyGuard.normalized()
        settingsCancellable = settingsStore.$settings
            .map(\.privacyGuard)
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] settings in
                self?.apply(settings)
            }
        scheduleExpiration()
    }

    deinit {
        expirationTask?.cancel()
    }

    var isPresentationModeActive: Bool {
        settings.isEnabled && settings.presentation.isActive()
    }

    func activatePresentationMode(duration: TimeInterval? = nil) {
        guard settings.isEnabled else { return }
        settingsStore.updatePrivacyGuardSettings { settings in
            settings.presentation.isActive = true
            settings.presentation.expiresAt = duration.map {
                Date().addingTimeInterval(max($0, 1))
            }
        }
    }

    func deactivatePresentationMode() {
        settingsStore.updatePrivacyGuardSettings { settings in
            settings.presentation.isActive = false
            settings.presentation.expiresAt = nil
        }
    }

    func beginTemporaryOverride(duration: TimeInterval) {
        guard settings.isEnabled else { return }
        settingsStore.updatePrivacyGuardSettings { settings in
            settings.temporaryOverrideUntil = Date().addingTimeInterval(max(duration, 1))
        }
    }

    func endTemporaryOverride() {
        settingsStore.updatePrivacyGuardSettings { settings in
            settings.temporaryOverrideUntil = nil
        }
    }

    private func apply(_ settings: PrivacyGuardSettings) {
        self.settings = settings.normalized()
        scheduleExpiration()
    }

    private func scheduleExpiration() {
        expirationTask?.cancel()
        guard settings.isEnabled else {
            expirationTask = nil
            return
        }
        let deadlines = [settings.presentation.expiresAt, settings.temporaryOverrideUntil]
            .compactMap { $0 }
            .filter { $0 > Date() }
        guard let nextDeadline = deadlines.min() else {
            expirationTask = nil
            return
        }

        let interval = nextDeadline.timeIntervalSinceNow
        expirationTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(max(interval, 0)))
            guard !Task.isCancelled, let self else { return }
            self.settingsStore.updatePrivacyGuardSettings { settings in
                settings = settings.normalized()
            }
        }
    }
}
