import AppKit
import Combine
import Foundation

@MainActor
final class ClipboardShelfCoordinator {
    private let settingsStore: DisplayPilotSettingsStore
    private let captureStore: ClipboardCaptureStore
    private let shelfStore: ClipboardShelfStore
    private let libraryStore: ClipboardLibraryStore
    private let panelController: ClipboardShelfPanelController
    private let openSettings: () -> Void
    var pausesAppShortcuts = false {
        didSet {
            if oldValue != pausesAppShortcuts, !cancellables.isEmpty {
                configureHotKey(settingsStore.settings.clipboard)
            }
        }
    }
    private var hotKeyService: HotKeyService?
    private var warmUpTask: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []

    init(
        settingsStore: DisplayPilotSettingsStore,
        captureStore: ClipboardCaptureStore,
        shelfStore: ClipboardShelfStore,
        libraryStore: ClipboardLibraryStore,
        keepsVisibleDuringUIQA: Bool = false,
        openSettings: @escaping () -> Void
    ) {
        self.settingsStore = settingsStore
        self.captureStore = captureStore
        self.shelfStore = shelfStore
        self.libraryStore = libraryStore
        self.panelController = ClipboardShelfPanelController(
            store: shelfStore,
            keepsVisibleDuringUIQA: keepsVisibleDuringUIQA
        )
        self.openSettings = openSettings
    }

    func start() {
        shelfStore.onOpenSettings = openSettings
        apply(settingsStore.settings.clipboard)
        settingsStore.$settings.map(\.clipboard).removeDuplicates().dropFirst().sink { [weak self] settings in
            self?.apply(settings)
        }.store(in: &cancellables)
        captureStore.$state.removeDuplicates().sink { [weak self] state in
            self?.captureStateChanged(state)
        }.store(in: &cancellables)
        captureStore.$capturedItemCount.dropFirst().sink { [weak self] _ in
            self?.scheduleWarmUp()
        }.store(in: &cancellables)
        NotificationCenter.default.publisher(for: .displayPilotClipboardStackDidChange)
            .receive(on: DispatchQueue.main)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in
                    await self?.shelfStore.refreshStackState(selectsStack: false)
                }
            }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .displayPilotClipboardLibraryDidChange)
            .receive(on: DispatchQueue.main)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.libraryStore.repositoryDidChange()
                    self.shelfStore.repositoryDidChange()
                    self.shelfStore.protectedVaultDidChange()
                    // repositoryDidChange reloads a visible shelf; warmUp owns the
                    // hidden path. Do not launch a second metadata/query load here.
                    if !self.shelfStore.isPresented {
                        self.shelfStore.warmUp()
                    }
                }
            }
            .store(in: &cancellables)
    }

    func stop() {
        hotKeyService?.unregister()
        hotKeyService = nil
        warmUpTask?.cancel()
        warmUpTask = nil
        cancellables.removeAll()
        shelfStore.hide()
        shelfStore.clearSensitiveCache()
        libraryStore.stop()
        shelfStore.onOpenSettings = nil
    }

    private func apply(_ settings: ClipboardSettings) {
        configureHotKey(settings)
        libraryStore.settingsDidChange()
        if settings.canAccessHistory {
            scheduleWarmUp()
        } else {
            shelfStore.hide()
            shelfStore.clearSensitiveCache()
        }
    }

    private func configureHotKey(_ settings: ClipboardSettings) {
        hotKeyService?.unregister()
        hotKeyService = nil
        shelfStore.hotKeyError = nil
        guard !pausesAppShortcuts, settings.canAccessHistory, settings.isShelfEnabled else { return }
        let service = HotKeyService(
            descriptor: .init(shortcut: settings.shelfHotKey, identifier: 60)
        ) { [weak self] in
            MainActor.assumeIsolated {
                guard let self,
                      self.settingsStore.settings.clipboard.canAccessHistory,
                      self.settingsStore.settings.clipboard.allowsShelfShortcut(
                        in: NSWorkspace.shared.frontmostApplication?.bundleIdentifier
                      )
                else { return }
                DisplayPilotPerformanceTracer.event("Clipboard-HotKey-Received")
                self.shelfStore.togglePresentation()
            }
        }
        do {
            try service.register()
            hotKeyService = service
        } catch {
            let message = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            shelfStore.hotKeyError = message
            ClipboardDiagnosticsPolicy.record(.shelfHotKeyRegistrationFailed)
            DisplayPilotLog.clipboard.error("Clipboard shelf hotkey registration failed")
        }
    }

    private func captureStateChanged(_ state: ClipboardCaptureRuntimeState) {
        switch state {
        case .monitoring:
            scheduleWarmUp()
        case .disabled, .failed:
            shelfStore.hide()
            shelfStore.clearSensitiveCache()
        case .starting:
            break
        }
    }

    private func scheduleWarmUp() {
        guard !shelfStore.isPresented, shelfStore.settings.canAccessHistory else { return }
        warmUpTask?.cancel()
        warmUpTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled, let self else { return }
            self.panelController.warmUp()
            self.shelfStore.warmUp()
        }
    }

}
