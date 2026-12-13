import AppKit
import CoreGraphics
import Foundation

@MainActor
final class ClipboardCutConfirmationFeedbackService {
    static let shared = ClipboardCutConfirmationFeedbackService()

    private let panelController = ClipboardCutConfirmationPanelController()
    private let secureInputChecker: any WindowSwitcherSecureInputChecking
    private let observers = ClipboardCutFeedbackObserverBag()
    private var sound: NSSound?

    init(
        secureInputChecker: any WindowSwitcherSecureInputChecking =
            SystemWindowSwitcherSecureInputChecker()
    ) {
        self.secureInputChecker = secureInputChecker
        observeInvalidationEvents()
    }

    func confirm(_ request: ClipboardCutConfirmationRequest) {
        guard !Task.isCancelled,
              Date().timeIntervalSince(request.occurredAt) <= 1.2,
              let mode = eligibleMode(for: request),
              let screen = targetScreen(for: request)
        else { return }

        panelController.show(request, on: screen)
        if mode.playsSound { playSoundIfIdle() }
    }

    func cancel() {
        panelController.hide()
        sound?.stop()
    }

    /// Resolves whether a request may show its notice. Internal so the
    /// secure-input rule for a full vault stays testable without a screen.
    func eligibleMode(
        for request: ClipboardCutConfirmationRequest
    ) -> ClipboardCutConfirmationMode? {
        let settings = DisplayPilotSettingsStore.shared.settings
        let mode: ClipboardCutConfirmationMode = request.kind == .vaultStored || request.kind == .vaultFull
            ? .visual : settings.clipboard.cutConfirmationMode
        // A full vault is reported even while secure input is active: that is
        // exactly when passwords are copied, and the notice carries no content.
        // It is the only signal that the capture was skipped.
        let reportsWithoutContent = request.kind == .vaultFull
        guard mode.showsFeedback,
              reportsWithoutContent || !secureInputChecker.isSecureInputEnabled(),
              !(settings.privacyGuard.isEnabled && settings.privacyGuard.presentation.isActive()),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == request.processIdentifier
        else { return nil }

        guard request.kind == .clipboard else { return mode }
        let clipboard = settings.clipboard
        guard clipboard.canCapture(at: Date()),
              request.sourceBundleIdentifier?.lowercased() != "com.apple.finder",
              !clipboard.isApplicationExcluded(request.sourceBundleIdentifier),
              clipboard.appRule(for: request.sourceBundleIdentifier)?.capturesHistory != false,
              request.pasteboardTypes.isDisjoint(with: Set(clipboard.excludedPasteboardTypes))
        else { return nil }
        return mode
    }

    private func playSoundIfIdle() {
        let sound = sound ?? NSSound(named: NSSound.Name("Tink"))
        self.sound = sound
        guard let sound, !sound.isPlaying else { return }
        sound.volume = 0.22
        sound.play()
    }

    private func targetScreen(for request: ClipboardCutConfirmationRequest) -> NSScreen? {
        if let displayIdentifier = request.sourceDisplayIdentifier,
           let screen = NSScreen.screens.first(where: {
               $0.displayPilotPersistentID == displayIdentifier
           }) {
            return screen
        }
        if let windowFrame = frontmostWindowFrame(processIdentifier: request.processIdentifier),
           let screen = NSScreen.displayPilotBestScreen(for: windowFrame) {
            return screen
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    private func frontmostWindowFrame(processIdentifier: Int32) -> CGRect? {
        guard processIdentifier > 0,
              let windows = CGWindowListCopyWindowInfo(
                  [.optionOnScreenOnly, .excludeDesktopElements],
                kCGNullWindowID
              ) as? [[String: Any]]
        else { return nil }
        for window in windows {
            guard (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == processIdentifier,
                  (window[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  frame.width > 0, frame.height > 0
            else { continue }
            return frame
        }
        return nil
    }

    private func observeInvalidationEvents() {
        let workspace = NSWorkspace.shared.notificationCenter
        let workspaceNames: [Notification.Name] = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.sessionDidResignActiveNotification,
            NSWorkspace.screensDidSleepNotification,
            NSWorkspace.willSleepNotification
        ]
        for name in workspaceNames {
            observers.append(workspace.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.cancel() }
            }, center: workspace)
        }
    }
}

private final class ClipboardCutFeedbackObserverBag: @unchecked Sendable {
    private var entries: [(center: NotificationCenter, token: NSObjectProtocol)] = []

    func append(_ token: NSObjectProtocol, center: NotificationCenter) {
        entries.append((center, token))
    }

    deinit {
        for entry in entries { entry.center.removeObserver(entry.token) }
    }
}
