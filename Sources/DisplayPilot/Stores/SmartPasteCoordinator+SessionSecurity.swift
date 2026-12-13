import AppKit
import Combine
import Foundation

@MainActor
extension SmartPasteCoordinator {
    func start() {
        guard !isSessionSecuritySuspended, cancellables.isEmpty else { return }
        rememberCurrentDestination()
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.rememberCurrentDestination()
                    self?.scheduleDestinationRefresh()
                }
            }
            .store(in: &cancellables)
        settingsStore.$settings
            .map { DisplayPilotFeatureCatalog.isEnabled(.clipboardCleanURL, settings: $0) }
            .removeDuplicates()
            .dropFirst()
            .sink { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.cleanURLFeatureAvailabilityDidChange()
                }
            }
            .store(in: &cancellables)
    }

    func stop() {
        resumesAfterSessionSecurity = false
        preparationTask?.cancel()
        destinationRefreshTask?.cancel()
        restorePendingPasteboardIfNeeded()
        cancellables.removeAll()
        cancel()
        purgeSessionSecurityState()
    }

    func rememberCurrentDestination() {
        guard !isSessionSecuritySuspended,
              let destination = destinationCapture.captureBaseDestinationImmediately(),
              destination.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              !SmartPasteInvocationSurfacePolicy.preservesPreviousDestination(
                  for: destination.bundleIdentifier
              ) else { return }
        rememberedDestination = destination
        rememberedTargetContext = try? targetInspector.inspect(destination, requiresFrontmost: true)
        rememberedAt = Date()
    }

    func beginSessionSecuritySuspension() {
        guard !isSessionSecuritySuspended else { return }
        resumesAfterSessionSecurity = !cancellables.isEmpty
        isSessionSecuritySuspended = true
        preparationTask?.cancel()
        destinationRefreshTask?.cancel()
        restorePendingPasteboardIfNeeded()
        cancellables.removeAll()
        cancel()
        purgeSessionSecurityState()
    }

    func suspendForSessionSecurity() async {
        beginSessionSecuritySuspension()
    }

    func purgeForSessionSecurity() async {
        await suspendForSessionSecurity()
        purgeSessionSecurityState()
    }

    func resumeAfterSessionSecurity(allowingRuntime: Bool = true) async {
        guard isSessionSecuritySuspended else { return }
        let shouldResume = resumesAfterSessionSecurity && allowingRuntime
        guard permissionChecker.isAccessibilityTrusted(prompt: false) else { return }
        resumesAfterSessionSecurity = false
        isSessionSecuritySuspended = false
        if shouldResume { start() }
    }

    private func purgeSessionSecurityState() {
        rememberedDestination = nil
        rememberedTargetContext = nil
        rememberedAt = nil
        sourceItems.removeAll(keepingCapacity: false)
        sourceText = ""
        sourceFormat = "Plain Text"
        targetContext = nil
        snapshot = nil
        preview = nil
        pendingRestore = nil
        error = nil
        lastMessage = nil
        isPresented = false
        isProcessing = false
        hasAcknowledgedTerminalRisk = false
    }
}
