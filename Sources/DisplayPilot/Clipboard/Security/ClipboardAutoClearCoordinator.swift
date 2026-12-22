import AppKit
import Combine
import CryptoKit
import Foundation

enum ClipboardAutoClearSessionEvent: Hashable, Sendable {
    case sessionLock
    case sleep
}

enum ClipboardAutoClearDecision: Equatable, Sendable {
    case unavailable
    case stale
    case deferForActiveOperation
    case clear
}

@MainActor
final class ClipboardAutoClearCoordinator {
    let settingsStore: DisplayPilotSettingsStore
    let pasteboard: any ClipboardHygienePasteboardAccess
    let secretDetector: ClipboardSecretDetector
    let urlSanitizer: ClipboardURLSanitizer
    let isClipboardOperationActive: @MainActor () -> Bool
    let featureRuntimeAccessProvider: ClipboardFeatureRuntimeAccessProvider
    var monitorTask: Task<Void, Never>?
    var clearTask: Task<Void, Never>?
    var automaticCleanTask: Task<Void, Never>?
    /// Survives lock, sleep and settings changes; the countdown started at the copy.
    var pendingTimedClear: (identity: ClipboardHygienePasteboardIdentity, observedAt: Date)?
    var now: @MainActor () -> Date = { Date() }
    var lastObservedIdentity: ClipboardHygienePasteboardIdentity?
    var settingsCancellable: AnyCancellable?
    var cleanURLAvailabilityCancellable: AnyCancellable?
    var clipboardOperationCancellables = Set<AnyCancellable>()
    var isRunning = false
    var isSessionSecuritySuspended = false
    var handledSessionEvents: Set<ClipboardAutoClearSessionEvent> = []
    var isClipboardDragActive = false

    init(
        settingsStore: DisplayPilotSettingsStore,
        pasteboard: any ClipboardHygienePasteboardAccess = NativeClipboardHygienePasteboardAccess(),
        secretDetector: ClipboardSecretDetector = ClipboardSecretDetector(),
        urlSanitizer: ClipboardURLSanitizer = ClipboardURLSanitizer(),
        isClipboardOperationActive: @escaping @MainActor () -> Bool = { false },
        featureRuntimeAccessProvider: @escaping ClipboardFeatureRuntimeAccessProvider = { _ in true }
    ) {
        self.settingsStore = settingsStore
        self.pasteboard = pasteboard
        self.secretDetector = secretDetector
        self.urlSanitizer = urlSanitizer
        self.isClipboardOperationActive = isClipboardOperationActive
        self.featureRuntimeAccessProvider = featureRuntimeAccessProvider
    }

    deinit {
        monitorTask?.cancel()
        clearTask?.cancel()
        automaticCleanTask?.cancel()
    }

    func start() {
        guard !isRunning,
              !isSessionSecuritySuspended,
              featureRuntimeAccessProvider(.clipboardHygiene)
        else { return }
        isRunning = true
        handledSessionEvents.removeAll()
        installSettingsObservation()
        installCleanURLAvailabilityObservation()
        reconcileObservation()
    }

    func stop() {
        isRunning = false
        cancelRuntimeResources()
        if !isSessionSecuritySuspended { handledSessionEvents.removeAll() }
    }

    func handle(_ event: ClipboardAutoClearSessionEvent) {
        handleSessionSecurityEvent(event)
    }

    func reconcileObservation(
        using clipboard: ClipboardSettings? = nil,
        preservingTimedClear: Bool = false
    ) {
        let clipboard = clipboard ?? settingsStore.settings.clipboard
        monitorTask?.cancel()
        monitorTask = nil
        if !preservingTimedClear {
            clearTask?.cancel()
            clearTask = nil
        }
        automaticCleanTask?.cancel()
        automaticCleanTask = nil
        lastObservedIdentity = nil
        if !clipboard.hygiene.isTimedAutoClearEnabled { pendingTimedClear = nil }
        reconcileClipboardOperationObservation(using: clipboard)
        guard isRunning,
              !isSessionSecuritySuspended,
              clipboard.isEnabled,
              clipboard.hygiene.isTimedAutoClearEnabled
                || (clipboard.hygiene.automaticallyCleansURLs
                    && featureRuntimeAccessProvider(.clipboardCleanURL))
        else { return }
        let current = pasteboard.snapshot()
        lastObservedIdentity = current.identity
        if !preservingTimedClear, pendingTimedClear?.identity == current.identity {
            // The settings publisher fires before the store holds the new value.
            scheduleTimedClear(for: current, hygiene: clipboard.hygiene)
        }
        monitorTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                self.observePasteboard()
            }
        }
    }

    func installSettingsObservation() {
        guard !isSessionSecuritySuspended, settingsCancellable == nil else { return }
        settingsCancellable = settingsStore.$settings
            .map(\.clipboard)
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] clipboard in
                self?.reconcileObservation(using: clipboard)
            }
    }

    func installCleanURLAvailabilityObservation() {
        guard !isSessionSecuritySuspended, cleanURLAvailabilityCancellable == nil else { return }
        cleanURLAvailabilityCancellable = settingsStore.$settings
            .map { $0.featureOverridesByID[DisplayPilotFeatureID.clipboardCleanURL.rawValue] ?? true }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                self?.cleanURLFeatureAvailabilityDidChange()
            }
    }

    func cleanURLFeatureAvailabilityDidChange() {
        automaticCleanTask?.cancel()
        automaticCleanTask = nil
        guard isRunning, !isSessionSecuritySuspended else { return }
        reconcileObservation(preservingTimedClear: true)
    }

    func reconcileClipboardOperationObservation(using clipboard: ClipboardSettings) {
        let shouldObserve = isRunning
            && !isSessionSecuritySuspended
            && clipboard.isEnabled
            && clipboard.hygiene.isActive
        guard shouldObserve else {
            clipboardOperationCancellables.removeAll()
            isClipboardDragActive = false
            return
        }
        guard clipboardOperationCancellables.isEmpty else { return }
        NotificationCenter.default.publisher(for: .displayPilotClipboardDragDidBegin)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in self?.isClipboardDragActive = true }
            }
            .store(in: &clipboardOperationCancellables)
        NotificationCenter.default.publisher(for: .displayPilotClipboardDragDidEnd)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in self?.isClipboardDragActive = false }
            }
            .store(in: &clipboardOperationCancellables)
    }

    var hasSettingsObservation: Bool { settingsCancellable != nil }
    var hasClipboardOperationObservation: Bool { !clipboardOperationCancellables.isEmpty }

    func observePasteboard() {
        guard isRunning,
              !isSessionSecuritySuspended,
              featureRuntimeAccessProvider(.clipboardHygiene)
        else { return }
        let current = pasteboard.snapshot()
        guard current.identity != lastObservedIdentity else { return }
        lastObservedIdentity = current.identity
        pendingTimedClear = nil
        clearTask?.cancel()
        automaticCleanTask?.cancel()
        let settings = settingsStore.settings.clipboard.hygiene

        if settings.automaticallyCleansURLs,
           featureRuntimeAccessProvider(.clipboardCleanURL),
           let text = current.text {
            let result = urlSanitizer.sanitize(
                text,
                excludedDomains: settings.cleanURLExcludedDomains
            )
            if result.didChange {
                scheduleAutomaticURLClean(result.cleaned, for: current)
                return
            }
        }
        scheduleTimedClear(for: current)
    }

}
