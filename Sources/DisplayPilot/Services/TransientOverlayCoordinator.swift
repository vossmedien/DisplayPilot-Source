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
    private var restorationTargets: [TransientOverlayID: TransientOverlayID] = [:]
    private var suppressesSensitiveOverlays = false

    func register(
        _ id: TransientOverlayID,
        present: (() -> Void)? = nil,
        dismiss: @escaping () -> Void
    ) {
        presenters[id] = present
        dismissers[id] = dismiss
    }

    func unregister(_ id: TransientOverlayID) {
        presenters.removeValue(forKey: id)
        dismissers.removeValue(forKey: id)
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
        let previousID = activeID
        if let previousID {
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
        if let previousID { dismissers[previousID]?() }
        DisplayPilotLog.app.debug("Transient overlay activated id=\(id.rawValue, privacy: .public)")
        return true
    }

    func didDismiss(_ id: TransientOverlayID) {
        guard activeID == id else {
            restorationTargets.removeValue(forKey: id)
            return
        }
        activeID = nil
        DisplayPilotLog.app.debug("Transient overlay dismissed id=\(id.rawValue, privacy: .public)")
        guard let restorationTarget = restorationTargets.removeValue(forKey: id),
              !isSensitiveOverlaySuppressed(restorationTarget),
              let present = presenters[restorationTarget]
        else { return }
        present()
    }

    func dismissActive() {
        guard let activeID else { return }
        self.activeID = nil
        restorationTargets.removeValue(forKey: activeID)
        dismissers[activeID]?()
    }

    func setSensitiveOverlaysSuppressed(_ isSuppressed: Bool) {
        suppressesSensitiveOverlays = isSuppressed
        guard isSuppressed, let activeID, isSensitiveOverlaySuppressed(activeID) else { return }
        self.activeID = nil
        restorationTargets.removeAll()
        dismissers[activeID]?()
    }

    func unregisterAll() {
        dismissActive()
        presenters.removeAll()
        dismissers.removeAll()
        restorationTargets.removeAll()
    }

    private func isSensitiveOverlaySuppressed(_ id: TransientOverlayID) -> Bool {
        guard suppressesSensitiveOverlays else { return false }
        return id == .clipboardShelf || id == .smartPaste || id == .cleanURL || id == .quickPanel || id == .imageActions || id == .projectAssets
            || id.rawValue.hasPrefix("extension.")
    }
}
