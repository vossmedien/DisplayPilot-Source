import AppKit
import Combine
import SwiftUI

@MainActor
extension ClipboardShelfPanelController {
    func handleDeactivation() {
        guard !keepsVisibleDuringUIQA, !store.isAuthenticatingProtectedVault else { return }
        // Ordering out for an accepted paste resigns focus as intended,
        // including protected items. Explicit hide/session lock still cancel.
        if !store.isPresented && store.isPasting { return }
        if menuTrackingDepth > 0 {
            deferredDeactivationDuringMenu = true
            return
        }
        if isClipboardDragActive {
            deferredDeactivationDuringDrag = true
            return
        }
        guard store.isPresented || store.isProtectedVaultUnlocked else { return }
        store.hide()
    }

    func schedulePanelResignCheck() {
        focusRequests.cancel()
        panelResignTask?.cancel()
        guard !store.isAuthenticatingProtectedVault else { return }
        panelResignTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled,
                  let self,
                  !self.store.isAuthenticatingProtectedVault,
                  self.menuTrackingDepth == 0,
                  !self.isClipboardDragActive,
                  self.panel?.attachedSheet == nil,
                  self.panel?.isKeyWindow == false
            else { return }
            self.handleDeactivation()
            self.panelResignTask = nil
        }
    }

    func menuTrackingDidBegin() {
        focusRequests.cancel()
        if menuTrackingDepth == 0 {
            deferredDeactivationDuringMenu = false
        }
        menuTrackingDepth += 1
        panelResignTask?.cancel()
        panelResignTask = nil
    }

    func menuTrackingDidEnd() {
        menuTrackingDepth = max(0, menuTrackingDepth - 1)
        guard menuTrackingDepth == 0,
              store.isPresented,
              let panel,
              panel.isVisible
        else { return }
        if deferredDeactivationDuringMenu {
            deferredDeactivationDuringMenu = false
            if store.previewedItemID == nil {
                handleDeactivation()
                return
            }
        }
        scheduleKeyFocus(for: panel)
    }

    func clipboardDragDidBegin() {
        focusRequests.cancel()
        isClipboardDragActive = true
        deferredDeactivationDuringDrag = false
        panelResignTask?.cancel()
        panelResignTask = nil
    }

    func clipboardDragDidEnd() {
        guard isClipboardDragActive else { return }
        isClipboardDragActive = false
        // AppKit can briefly resign the nonactivating shelf panel while it owns
        // an internal drag session. Treating that transition like an outside
        // click closed the shelf immediately after the first successful drop,
        // which made every subsequent organization action appear broken.
        // Real outside clicks are handled again as soon as the drag ends.
        deferredDeactivationDuringDrag = false
        guard store.isPresented, let panel, panel.isVisible else { return }
        scheduleKeyFocus(for: panel)
    }

    func scheduleKeyFocus(for panel: ClipboardShelfPanel) {
        focusRequests.schedule(
            isEligible: { [weak self, weak panel] in
                // The end of a drag or menu must not take key focus back from
                // the password dialog that its drop or menu item just opened.
                self?.store.isPresented == true && panel?.isVisible == true
                    && self?.store.isAuthenticatingProtectedVault == false
            },
            focus: { [weak self, weak panel] in
                guard let self, let panel else { return }
                panel.makeKey()
                self.store.requestSearchFocus()
            }
        )
    }

    func scheduleContentIfNeeded(in panel: ClipboardShelfPanel) {
        guard !hasInstalledContent, contentTask == nil else { return }
        contentTask = Task { [weak self, weak panel] in
            try? await Task.sleep(for: .milliseconds(24))
            guard !Task.isCancelled, let self, let panel else { return }
            self.installContentIfNeeded(in: panel)
            self.contentTask = nil
        }
    }

    func installContentIfNeeded(in panel: ClipboardShelfPanel) {
        guard !hasInstalledContent else { return }
        panel.contentView = NSHostingView(rootView: ClipboardShelfView(store: store))
        hasInstalledContent = true
    }

    func makeSkeletonView() -> NSView {
        let effectView = NSVisualEffectView()
        effectView.material = .hudWindow
        effectView.blendingMode = .behindWindow
        effectView.state = .active
        let indicator = NSProgressIndicator()
        indicator.style = .spinning
        indicator.controlSize = .small
        indicator.startAnimation(nil)
        indicator.translatesAutoresizingMaskIntoConstraints = false
        effectView.addSubview(indicator)
        NSLayoutConstraint.activate([
            indicator.centerXAnchor.constraint(equalTo: effectView.centerXAnchor),
            indicator.centerYAnchor.constraint(equalTo: effectView.centerYAnchor)
        ])
        return effectView
    }

}
