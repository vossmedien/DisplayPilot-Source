import Foundation

struct TransientOverlayID: RawRepresentable, Equatable, Hashable, Sendable {
    let rawValue: String

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    static let windowSwitcher = TransientOverlayID(rawValue: "window-switcher")
    static let clipboardShelf = TransientOverlayID(rawValue: "clipboard-shelf")
    static let snapHUD = TransientOverlayID(rawValue: "snap-hud")
    static let commandPalette = TransientOverlayID(rawValue: "command-palette")
    static let smartPaste = TransientOverlayID(rawValue: "smart-paste")
    static let cleanURL = TransientOverlayID(rawValue: "clean-url")
    static let quickPanel = TransientOverlayID(rawValue: "quick-panel")
    static let imageActions = TransientOverlayID(rawValue: "image-actions")
    static let projectAssets = TransientOverlayID(rawValue: "project-assets")

    static func `extension`(_ extensionID: DisplayPilotExtensionID) -> TransientOverlayID {
        TransientOverlayID(rawValue: "extension.\(extensionID.rawValue)")
    }
}

@MainActor
final class TransientOverlayCoordinator {
    private(set) var activeID: TransientOverlayID?
    private var presenters: [TransientOverlayID: () -> Void] = [:]
    private var dismissers: [TransientOverlayID: () -> Void] = [:]
    private var suspenders: [TransientOverlayID: () -> Bool] = [:]
    /// Overlays that are only covered and come back once the screen is free.
    private var suspendedIDs: [TransientOverlayID] = []
    private var restorationTargets: [TransientOverlayID: TransientOverlayID] = [:]
    private var suppressesSensitiveOverlays = false

    func register(
        _ id: TransientOverlayID,
        present: (() -> Void)? = nil,
        suspend: (() -> Bool)? = nil,
        dismiss: @escaping () -> Void
    ) {
        presenters[id] = present
        suspenders[id] = suspend
        dismissers[id] = dismiss
    }

    func unregister(_ id: TransientOverlayID) {
        presenters.removeValue(forKey: id)
        dismissers.removeValue(forKey: id)
        suspenders.removeValue(forKey: id)
        suspendedIDs.removeAll { $0 == id }
        restorationTargets.removeValue(forKey: id)
        restorationTargets = restorationTargets.filter { $0.value != id }
        if activeID == id { activeID = nil }
    }

    @discardableResult
    func requestPresentation(
        of id: TransientOverlayID,
        restoresPreviousOnDismiss: Bool = false
    ) -> Bool {
        guard !isSensitiveOverlaySuppressed(id) else {
            DisplayPilotLog.app.notice("Sensitive transient overlay suppressed by presentation mode")
            return false
        }
        guard activeID != id else { return true }
        suspendedIDs.removeAll { $0 == id }
        let previousID = activeID
        let previousIsSuspendable = previousID.map { suspenders[$0] != nil } ?? false
        if let previousID, !previousIsSuspendable {
            restorationTargets.removeValue(forKey: previousID)
        }
        if restoresPreviousOnDismiss,
           let previousID,
           presenters[previousID] != nil {
            restorationTargets[id] = previousID
        } else {
            restorationTargets.removeValue(forKey: id)
        }
        activeID = id
        if let previousID { yield(previousID) }
        DisplayPilotLog.app.debug("Transient overlay activated id=\(id.rawValue, privacy: .public)")
        return true
    }

    func didDismiss(_ id: TransientOverlayID) {
        guard activeID == id else {
            restorationTargets.removeValue(forKey: id)
            suspendedIDs.removeAll { $0 == id }
            return
        }
        activeID = nil
        DisplayPilotLog.app.debug("Transient overlay dismissed id=\(id.rawValue, privacy: .public)")
        if let restorationTarget = restorationTargets.removeValue(forKey: id),
           !isSensitiveOverlaySuppressed(restorationTarget),
           let present = presenters[restorationTarget] {
            present()
        }
        if activeID == nil, let suspended = suspendedIDs.last { restoreSuspended(suspended) }
    }

    /// Brings a covered overlay back, dismissing whatever covers it.
    func restoreSuspended(_ id: TransientOverlayID) {
        guard suspendedIDs.contains(id), let present = presenters[id] else { return }
        let restorationTarget = restorationTargets[id]
        guard requestPresentation(of: id) else { return }
        restorationTargets[id] = restorationTarget
        present()
    }

    func dismissActive() {
        purgeSuspended { _ in true }
        guard let activeID else { return }
        self.activeID = nil
        restorationTargets.removeValue(forKey: activeID)
        dismissers[activeID]?()
    }

    func setSensitiveOverlaysSuppressed(_ isSuppressed: Bool) {
        suppressesSensitiveOverlays = isSuppressed
        guard isSuppressed else { return }
        purgeSuspended(where: isSensitiveOverlaySuppressed)
        guard let activeID, isSensitiveOverlaySuppressed(activeID) else { return }
        self.activeID = nil
        restorationTargets.removeAll()
        dismissers[activeID]?()
    }

    func unregisterAll() {
        dismissActive()
        presenters.removeAll()
        dismissers.removeAll()
        suspenders.removeAll()
        restorationTargets.removeAll()
    }

    private func yield(_ id: TransientOverlayID) {
        guard let suspend = suspenders[id] else {
            dismissers[id]?()
            return
        }
        if suspend() { suspendedIDs.append(id) }
    }

    /// Lock and privacy mode discard covered content like visible content.
    private func purgeSuspended(where matches: (TransientOverlayID) -> Bool) {
        let purged = suspendedIDs.filter(matches)
        suspendedIDs.removeAll(where: matches)
        for id in purged {
            restorationTargets.removeValue(forKey: id)
            dismissers[id]?()
        }
    }

    private func isSensitiveOverlaySuppressed(_ id: TransientOverlayID) -> Bool {
        guard suppressesSensitiveOverlays else { return false }
        return id == .clipboardShelf || id == .smartPaste || id == .cleanURL || id == .quickPanel || id == .imageActions || id == .projectAssets
            || id.rawValue.hasPrefix("extension.")
    }
}
