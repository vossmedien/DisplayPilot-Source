import AppKit
import Combine
import Dispatch
import Foundation

extension WindowSwitcherStore {
    func startRuntimeLifecycle() {
        if lifecycleCancellables.isEmpty {
            let workspaceCenter = NSWorkspace.shared.notificationCenter
            workspaceCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)
                .sink { @Sendable [weak self] notification in
                    guard let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                        as? NSRunningApplication
                    else { return }
                    let processIdentifier = application.processIdentifier
                    Task { @MainActor [weak self] in
                        self?.handleApplicationTermination(processIdentifier: processIdentifier)
                    }
                }
                .store(in: &lifecycleCancellables)

            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
                .sink { @Sendable [weak self] _ in
                    Task { @MainActor [weak self] in self?.synchronizePreviewPermissionState() }
                }
                .store(in: &lifecycleCancellables)
        }

        if memoryPressureSource == nil {
            let source = DispatchSource.makeMemoryPressureSource(
                eventMask: [.warning, .critical],
                queue: .main
            )
            source.setEventHandler { [weak self] in
                MainActor.assumeIsolated { self?.handleMemoryPressure() }
            }
            source.resume()
            memoryPressureSource = source
        }
    }

    func stopRuntimeLifecycle() {
        lifecycleCancellables.removeAll()
        memoryPressureSource?.cancel()
        memoryPressureSource = nil
        itemLoadTask?.cancel()
        itemLoadTask = nil
        enrichmentTask?.cancel()
        enrichmentTask = nil
        stopPresentedWindowLivenessMonitoring()
        cancelActivePreviewCapture()
        isLoadingItems = false
        commitsSelectionWhenReady = false
    }

    func suspendForSessionSecurity() {
        isSessionSecuritySuspended = true
        stopRuntimeLifecycle()
        let wasPresented = isPresented
        isPresented = false
        isLoadingItems = false
        commitsSelectionWhenReady = false
        itemLoadTask?.cancel()
        itemLoadTask = nil
        stopPresentedWindowLivenessMonitoring()
        enrichmentTask?.cancel()
        enrichmentTask = nil
        presentationStability.clear()
        purgeForSessionSecurity()
        refreshPresentationState()
        if wasPresented { onTransientDismissed?() }
    }

    func purgeForSessionSecurity() {
        purgeAllPreviews(reason: "session-security")
    }

    func resumeAfterSessionSecurity() {
        endSessionSecuritySuspension()
        guard !isPresented else { return }
        warmUpItems()
    }

    func endSessionSecuritySuspension() {
        isSessionSecuritySuspended = false
        synchronizePreviewPermissionState()
    }

    func handleMemoryPressure() {
        purgeAllPreviews(reason: "memory-pressure")
    }

    func handleLockOrSleep() {
        purgeAllPreviews(reason: "session-inactive")
    }

    func handleApplicationTermination(processIdentifier: pid_t) {
        WindowSwitcherProcessGenerationRegistry.shared.retire(
            processIdentifier: processIdentifier
        )
        cancelActivePreviewCapture()
        previewCache.remove(processIdentifier: processIdentifier)
        let removedIDs = Set(
            (items + warmedItems)
                .filter { $0.processIdentifier == processIdentifier }
                .map(\.id)
        )
        for itemID in removedIDs {
            previewsByItemID.removeValue(forKey: itemID)
            previewCellsByItemID.removeValue(forKey: itemID)
        }
        items.removeAll { $0.processIdentifier == processIdentifier }
        warmedItems.removeAll { $0.processIdentifier == processIdentifier }
        selectedIndex = min(selectedIndex, max(filteredItems.count - 1, 0))
        refreshPresentationState()
        if isPresented { capturePreviews() }
    }

    func synchronizePreviewPermissionState() {
        let current = permissionChecker.isScreenRecordingTrusted(prompt: false)
        guard current != lastLivePreviewPermission else { return }
        lastLivePreviewPermission = current
        purgeAllPreviews(reason: "permission-change")
        refreshPresentationState()
    }

    func purgeAllPreviews(reason: String = "privacy-change") {
        let metrics = previewCache.metrics().privacySafeDescription
        cancelActivePreviewCapture()
        previewCache.purge()
        previewsByItemID.removeAll(keepingCapacity: false)
        for index in items.indices {
            items[index].previewState = .pending
        }
        for (itemID, cell) in previewCellsByItemID {
            if let item = item(withID: itemID),
               privacyDecision(for: item).protectionMode != nil {
                cell.update(preview: nil, state: .unavailable(Self.protectedPreviewReason))
            } else {
                cell.update(preview: nil, state: .pending)
            }
        }
        Self.logger.info(
            "Preview cache purge reason=\(reason, privacy: .public) \(metrics, privacy: .public)"
        )
    }
}
