import AppKit
import Combine
import SwiftUI

@MainActor
extension ClipboardShelfPanelController {
    func position(_ panel: NSPanel) {
        let screen = destinationScreen ?? NSScreen.displayPilotBestScreen(
            for: CGRect(origin: NSEvent.mouseLocation, size: CGSize(width: 1, height: 1))
        ) ?? NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let width = preferredWidth(inside: visibleFrame)
        let size = CGSize(width: width, height: preferredHeight)
        let targetFrame = NSRect(
            x: visibleFrame.midX - width / 2,
            y: visibleFrame.minY + 20,
            width: size.width,
            height: size.height
        )
        if panel.frame != targetFrame {
            panel.setFrame(targetFrame, display: false)
        }
    }

    var destinationScreen: NSScreen? {
        guard let displayIdentifier = store.destination?.displayIdentifier else { return nil }
        return NSScreen.screens.first { $0.displayPilotPersistentID == displayIdentifier }
    }

    var preferredHeight: CGFloat {
        ClipboardShelfMetrics.panelHeight(for: store.settings.overlayStyle)
    }

    func preferredWidth(inside visibleFrame: NSRect) -> CGFloat {
        ClipboardShelfPanelLayout.preferredWidth(
            style: store.settings.overlayStyle,
            itemCount: store.cells.count,
            visibleFrameWidth: visibleFrame.width
        )
    }

    func handle(_ event: NSEvent) -> Bool {
        guard let command = ClipboardShelfKeyCommand.command(for: event) else { return false }
        if store.deletionControlHasFocus, command == .space { return false }
        switch command {
        case .cancel: store.cancelSequenceSelectionOrHide()
        case .commit:
            guard !store.isSelectingForDeletion else { return true }
            store.hasSequenceSelection
                ? store.commitSequenceSelection()
                : store.commitSelection()
        case .copyOnly:
            if !store.isSelectingForDeletion { store.commitSelection(copyOnly: true) }
        case .pastePlainText:
            if !store.isSelectingForDeletion { store.commitSelection(asPlainText: true) }
        case .previous: store.navigate(.previous)
        case .next: store.navigate(.next)
        case .previousScope: store.cycleScope(.previous)
        case .nextScope: store.cycleScope(.next)
        case .deleteBackward: store.deleteBackwardOrSelection()
        case .deleteSelection: store.deleteSelection()
        case .space:
            if store.isSelectingForDeletion {
                if let id = store.selectedItemID { store.toggleDeletionSelection(itemID: id) }
                return true
            }
            switch ClipboardShelfSpaceKeyAction.resolve(
                searchText: store.searchText,
                previewIsVisible: store.previewedItemID != nil
            ) {
            case .togglePreview: store.togglePreview()
            case .toggleSequenceSelection: store.toggleSequenceSelection()
            case .appendToSearch: store.updateSearch(with: " ")
            }
        case .togglePreview: store.togglePreview()
        case .saveSnippet: store.saveSelectionAsSnippet()
        case .rename:
            if let id = store.selectedItemID { store.beginRenaming(itemID: id) }
        case .quickPaste(let index):
            if !store.isSelectingForDeletion { store.quickPaste(at: index) }
        case .clearSearch: store.clearSearch()
        case .search(let value):
            store.updateSearch(with: value)
            store.requestSearchFocus()
        }
        return true
    }

    func installOutsideClickMonitor() {
        removeOutsideClickMonitor()
        guard !keepsVisibleDuringUIQA else { return }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            // NSEvent monitors run on AppKit's main thread. Avoid re-queuing a
            // password-dialog click until after authentication has completed.
            MainActor.assumeIsolated {
                self?.handleOutsideClick()
            }
        }
    }

    func handleOutsideClick() {
        // The system password dialog is outside this process too. Only the
        // explicit, still-locked authentication owns this temporary exception.
        guard !store.isAuthenticatingProtectedVault else { return }
        if menuTrackingDepth > 0 {
            deferredDeactivationDuringMenu = true
            return
        }
        if isClipboardDragActive {
            deferredDeactivationDuringDrag = true
            return
        }
        store.hide()
    }

    func removeOutsideClickMonitor() {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
    }
}
