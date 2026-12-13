import AppKit
import Combine
import Foundation

@MainActor
final class ClipboardCaptureStore: ObservableObject {
    typealias SessionFactory = @MainActor (
        ClipboardSettings,
        @escaping ClipboardCapturePipeline.OutcomeHandler
    ) throws -> any ClipboardCaptureSessioning

    @Published var state: ClipboardCaptureRuntimeState = .disabled
    @Published private(set) var capturedItemCount = 0
    @Published private(set) var rejectedItemCount = 0
    var onAutomationMetadata: ((ClipboardAutomationMetadata) -> Void)?
    var onRepositoryChanged: (() -> Void)?
    var onProtectedVaultChanged: (() -> Void)?

    let settingsStore: DisplayPilotSettingsStore
    let repositoryProvider: ClipboardRepositoryProvider
    private let sessionFactory: SessionFactory
    var session: (any ClipboardCaptureSessioning)?
    var startingSession: (any ClipboardCaptureSessioning)?
    var settingsCancellable: AnyCancellable?
    var transitionTask: Task<Void, Never>?
    var resumeTask: Task<Void, Never>?
    var generation = 0
    var isPrivacySuspended = false
    var resumesAfterSessionSecurity = false
    var sessionSecurityCleanupStarted = false
    var sessionSecurityPurgeStarted = false

    init(
        settingsStore: DisplayPilotSettingsStore,
        repositoryProvider: ClipboardRepositoryProvider = ClipboardRepositoryProvider(),
        contextResolver: (any ClipboardCaptureContextResolving)? = nil,
        sensitiveVault: any SensitiveClipboardVaultStoring = SensitiveClipboardVaultService.shared,
        featureRuntimeAccessProvider: @escaping ClipboardFeatureRuntimeAccessProvider = { _ in true },
        sessionFactory: SessionFactory? = nil
    ) {
        self.settingsStore = settingsStore
        self.repositoryProvider = repositoryProvider
        let resolvedContextResolver = contextResolver ?? ClipboardCaptureContextResolver(
            settingsStore: settingsStore
        )
        self.sessionFactory = sessionFactory ?? { settings, outcomeHandler in
            try NativeClipboardCaptureSessionFactory.make(
                settings: settings,
                device: settingsStore.localDevice,
                repository: try repositoryProvider.repository(),
                contextResolver: resolvedContextResolver,
                sensitiveVault: sensitiveVault,
                featureRuntimeAccessProvider: featureRuntimeAccessProvider,
                outcomeHandler: outcomeHandler
            )
        }
    }

    func start() {
        guard settingsCancellable == nil, !isPrivacySuspended else { return }
        settingsCancellable = settingsStore.$settings
            .map(\.clipboard)
            .removeDuplicates()
            .sink { [weak self] settings in
                self?.scheduleTransition(to: settings)
            }
    }

    func stop() {
        if !isPrivacySuspended { resumesAfterSessionSecurity = false }
        settingsCancellable = nil
        transitionTask?.cancel()
        resumeTask?.cancel()
        transitionTask = nil
        resumeTask = nil
        generation += 1
        let currentSession = session
        let currentStartingSession = startingSession
        session = nil
        startingSession = nil
        state = .disabled
        Task { @MainActor in
            await currentSession?.stop()
            await currentStartingSession?.stop()
            await self.repositoryProvider.clearSensitiveCache()
            if !self.settingsStore.settings.clipboard.isSyncEnabled {
                self.repositoryProvider.release()
            }
        }
    }

    func scheduleTransition(to settings: ClipboardSettings) {
        generation += 1
        let targetGeneration = generation
        transitionTask?.cancel()
        transitionTask = Task { @MainActor [weak self] in
            await self?.transition(to: settings, generation: targetGeneration)
        }
    }

    private func transition(to settings: ClipboardSettings, generation: Int) async {
        guard generation == self.generation, !Task.isCancelled else { return }
        scheduleResumeIfNeeded(settings)
        guard !isPrivacySuspended else { return }
        guard settings.canCapture(at: Date()) else {
            let currentSession = session
            let currentStartingSession = startingSession
            session = nil
            startingSession = nil
            state = .disabled
            await currentSession?.stop()
            await currentStartingSession?.stop()
            guard generation == self.generation, !Task.isCancelled else { return }
            await repositoryProvider.clearSensitiveCache()
            guard generation == self.generation, !Task.isCancelled else { return }
            if !settings.isSyncEnabled { repositoryProvider.release() }
            return
        }

        if let currentStartingSession = startingSession {
            startingSession = nil
            await currentStartingSession.stop()
            guard generation == self.generation, !Task.isCancelled else { return }
        }

        let currentSession = session
        if let currentSession {
            await currentSession.update(settings: settings)
            guard generation == self.generation, !Task.isCancelled else { return }
        }

        do {
            let repository = try repositoryProvider.repository()
            try await repository.prepare()
            guard generation == self.generation, !Task.isCancelled else { return }
            try await repository.setHistorySyncTrackingEnabled(
                settings.isSyncEnabled && settings.syncsHistory
            )
            guard generation == self.generation, !Task.isCancelled else { return }
        } catch {
            guard generation == self.generation, !Task.isCancelled else { return }
            state = .failed
            DisplayPilotLog.clipboard.error("Clipboard history sync tracking setup failed without sensitive details")
            return
        }

        if currentSession != nil {
            state = .monitoring
            return
        }

        state = .starting
        var nextSession: (any ClipboardCaptureSessioning)?
        do {
            let createdSession = try sessionFactory(settings) { [weak self] outcome in
                await self?.record(outcome)
            }
            nextSession = createdSession
            startingSession = createdSession
            try await createdSession.start()
            guard generation == self.generation, !Task.isCancelled else {
                await createdSession.stop()
                if startingSession === createdSession { startingSession = nil }
                return
            }
            startingSession = nil
            session = createdSession
            state = .monitoring
        } catch {
            await nextSession?.stop()
            if let nextSession, startingSession === nextSession { startingSession = nil }
            guard generation == self.generation, !Task.isCancelled else { return }
            state = .failed
            DisplayPilotLog.clipboard.error("Clipboard capture startup failed without sensitive details")
        }
    }

    private func scheduleResumeIfNeeded(_ settings: ClipboardSettings) {
        resumeTask?.cancel()
        guard settings.isEnabled, settings.hasAcceptedPrivacyDisclosure,
              let pausedUntil = settings.pausedUntil, pausedUntil > Date() else { return }
        guard !settings.isPausedIndefinitely(relativeTo: Date()) else { return }
        let delay = pausedUntil.timeIntervalSinceNow
        resumeTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(max(delay, 0)))
            guard !Task.isCancelled, let self else { return }
            self.scheduleTransition(to: self.settingsStore.settings.clipboard)
        }
    }

    private func record(_ outcome: ClipboardCaptureOutcome) {
        guard !isPrivacySuspended else { return }
        switch outcome {
        case .stored(let result):
            capturedItemCount += 1
            onRepositoryChanged?()
            if let metadata = result.automationMetadata {
                onAutomationMetadata?(metadata)
            }
        case .protected:
            capturedItemCount += 1
            onProtectedVaultChanged?()
            ClipboardCutConfirmationFeedbackService.shared.confirm(.vaultStored(
                processIdentifier: NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
            ))
        case .rejected(.vaultFull):
            rejectedItemCount += 1
            ClipboardCutConfirmationFeedbackService.shared.confirm(.vaultFull(
                processIdentifier: NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
            ))
        case .rejected:
            rejectedItemCount += 1
        case .failed:
            state = .failed
            DisplayPilotLog.clipboard.error("Clipboard capture outcome failed without sensitive details")
        }
    }
}
