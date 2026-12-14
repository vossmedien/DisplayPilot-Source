import Foundation

extension WindowSwitcherStore {
    func focusItem(withID itemID: String) -> DisplayPilotActionResult {
        guard allowsRuntimeAction else {
            return .failure(L10n.string(
                "actions.windowSwitcher.disabled",
                "Der Fensterwechsler ist deaktiviert."
            ))
        }
        guard let item = (items + warmedItems).first(where: { $0.id == itemID }) else {
            return .failure(L10n.string("actions.window.notFound", "Fenster nicht gefunden."))
        }
        guard privacyDecision(for: item).protectionMode == nil else {
            return .failure(L10n.string("actions.window.protected", "Dieses Fenster ist geschützt."))
        }
        do {
            try focuser.focus(item)
            onSelectedItemFocused?(item)
            return .success(L10n.format("actions.window.focused", "%@ fokussiert.", item.appName))
        } catch {
            return .failure(PrivacyRedactor.redactSensitiveText(error.localizedDescription))
        }
    }

    func commitSelection() {
        guard allowsPresentedRuntimeAction else {
            if isPresented { cancel() }
            return
        }

        if isLoadingItems, selectedItem == nil {
            commitsSelectionWhenReady = true
            return
        }

        guard let selectedItem else {
            dismissOverlay(refreshPresentation: true)
            return
        }

        dismissOverlay(refreshPresentation: false)

        do {
            let startedAt = ContinuousClock.now
            try focuser.focusForSwitching(selectedItem)
            let elapsed = startedAt.duration(to: .now)
            if elapsed > .milliseconds(150) {
                WindowSwitcherPerformanceTracer.slowPath("Window switcher focus exceeded 150 ms: \(String(describing: elapsed))")
            }
            lastMessage = L10n.format("windowSwitcher.focused", "Fokussiert: %@", selectedItem.displayTitle)
            DiagnosticsEventStore.shared.recordInfo(
                source: "WindowSwitcher",
                message: diagnosticActionMessage(.focus)
            )
            onSelectedItemFocused?(selectedItem)
        } catch {
            handle(error)
        }
    }

    func dismissOverlay(refreshPresentation: Bool) {
        let wasPresented = isPresented
        isPresented = false
        isLoadingItems = false
        commitsSelectionWhenReady = false
        itemLoadTask?.cancel()
        stopPresentedWindowLivenessMonitoring()
        cancelActivePreviewCapture()
        presentationStability.clear()
        if refreshPresentation {
            refreshPresentationState()
        }
        if wasPresented { onTransientDismissed?() }
    }

    func commitPendingSelectionIfNeeded() {
        guard commitsSelectionWhenReady, isPresented, !isLoadingItems else {
            return
        }

        commitsSelectionWhenReady = false
        commitSelection()
    }

    func perform(_ action: WindowSwitcherAction, on item: WindowSwitcherItem? = nil) {
        guard allowsPresentedRuntimeAction,
              isActionAvailable(action) else {
            return
        }

        guard let item = item ?? selectedItem else {
            return
        }

        if let snap = action.snapAction, focuser is WindowSwitcherFocusService,
           let recovery = windowLayoutStore.service as? WindowRecoveryService {
            snapSelectedItem(item, action: action, snap: snap, recovery: recovery)
            return
        }

        if action == .focus {
            select(item)
            commitSelection()
            return
        }

        do {
            if action == .saveWindowLayout {
                _ = windowLayoutStore.captureNewLayout()
            } else if action == .saveWindowPosition {
                guard try saveWindowPosition(for: item) else {
                    return
                }
            } else {
                try focuser.perform(action, on: item)
            }
            lastMessage = actionMessage(action: action, item: item)
            DiagnosticsEventStore.shared.recordInfo(
                source: "WindowSwitcher",
                message: diagnosticActionMessage(action)
            )
            if action == .close {
                warmedItems.removeAll { $0.id == item.id }
                warmedItemsCapturedAt = Date()
                scheduleItemRefresh(
                    delayNanoseconds: 300_000_000,
                    preservePresentedSnapshot: false
                )
            } else if action.requiresCompleteVisibilityRefresh {
                loadAllKnownItems()
            } else {
                loadItems()
            }
        } catch {
            handle(error)
        }
    }

    func performCustomSnapPreset(_ preset: WindowSnapPreset, on item: WindowSwitcherItem? = nil) {
        guard allowsPresentedRuntimeAction,
              allowsWindowManagementActions,
              let item = item ?? selectedItem else {
            return
        }

        do {
            try focuser.perform(preset, on: item)
            lastMessage = L10n.format("windowSwitcher.action.customSnap", "Position angewendet: %@", preset.displayName)
            DiagnosticsEventStore.shared.recordInfo(
                source: "WindowSwitcher",
                message: diagnosticActionMessage(.saveWindowPosition)
            )
            loadItems()
        } catch {
            handle(error)
        }
    }

    func actionMessage(action: WindowSwitcherAction, item: WindowSwitcherItem) -> String {
        switch action {
        case .focus:
            return L10n.format("windowSwitcher.action.focused", "Fokussiert: %@", item.displayTitle)
        case .close:
            return L10n.format("windowSwitcher.action.closed", "Geschlossen: %@", item.displayTitle)
        case .minimizeOrRestore:
            return L10n.format("windowSwitcher.action.minimized", "Minimiert oder wiederhergestellt: %@", item.displayTitle)
        case .hideOrShowApp:
            return L10n.format("windowSwitcher.action.hidden", "Fenster ein-/ausgeblendet: %@", item.appName)
        case .toggleFullscreen:
            return L10n.format("windowSwitcher.action.fullscreen", "Vollbild umgeschaltet: %@", item.displayTitle)
        case .moveToCurrentDisplay:
            return L10n.format("windowSwitcher.action.movedDisplay", "Auf aktuelles Display bewegt: %@", item.displayTitle)
        case .snapLeftHalf, .snapRightHalf, .snapTopHalf, .snapBottomHalf,
             .snapTopLeftQuarter, .snapTopRightQuarter, .snapBottomLeftQuarter,
             .snapBottomRightQuarter, .snapLeftThird, .snapCenterThird,
             .snapRightThird, .snapLeftTwoThirds, .snapRightTwoThirds,
             .snapTopThird, .snapMiddleThird, .snapBottomThird,
             .snapTopTwoThirds, .snapBottomTwoThirds, .snapCenter,
             .snapGrow, .snapShrink, .snapMaximize, .snapAlmostMaximize, .snapMaximizeWidth,
             .snapMaximizeHeight, .snapNextDisplay, .snapPreviousDisplay,
             .snapCycleHalves, .snapCycleThirds, .snapCycleVerticalThirds,
             .snapCycleTwoThirds, .snapCycleQuarters:
            return L10n.format("windowSwitcher.action.snapped", "Fenster ausgerichtet: %@", item.displayTitle)
        case .undoLastWindowChange:
            return L10n.string("windowSwitcher.action.undoneWindowChange", "Letzte Fensterposition zurückgesetzt.")
        case .saveWindowPosition:
            return windowLayoutStore.lastMessage ?? L10n.string("windowSwitcher.action.savedPosition", "Fensterposition gespeichert.")
        case .saveWindowLayout:
            return L10n.string("windowSwitcher.action.savedLayout", "Fensterlayout gespeichert.")
        }
    }

    private func saveWindowPosition(for item: WindowSwitcherItem) throws -> Bool {
        try focuser.focus(item)
        windowLayoutStore.captureFocusedWindowSnapPreset(named: customSnapPresetName(for: item))
        if let error = windowLayoutStore.lastError {
            lastError = PrivacyRedactor.redactSensitiveText(error)
            DiagnosticsEventStore.shared.recordError(source: "WindowSwitcher", message: lastError)
            return false
        }
        return true
    }

    private func customSnapPresetName(for item: WindowSwitcherItem) -> String {
        L10n.format("windowSwitcher.savedPosition.name", "%@ Position", item.appName)
    }

    func diagnosticActionMessage(_ action: WindowSwitcherAction) -> String {
        L10n.format(
            "windowSwitcher.diagnostics.action",
            "Fensteraktion ausgeführt: %@.",
            action.rawValue
        )
    }
}

private extension WindowSwitcherAction {
    var requiresCompleteVisibilityRefresh: Bool {
        switch self {
        case .minimizeOrRestore, .hideOrShowApp:
            true
        case .focus, .close, .toggleFullscreen, .moveToCurrentDisplay,
             .snapLeftHalf, .snapRightHalf, .snapTopHalf, .snapBottomHalf,
             .snapTopLeftQuarter, .snapTopRightQuarter, .snapBottomLeftQuarter,
             .snapBottomRightQuarter, .snapLeftThird, .snapCenterThird,
             .snapRightThird, .snapLeftTwoThirds, .snapRightTwoThirds,
             .snapTopThird, .snapMiddleThird, .snapBottomThird,
             .snapTopTwoThirds, .snapBottomTwoThirds, .snapCenter,
             .snapGrow, .snapShrink, .snapMaximize, .snapAlmostMaximize, .snapMaximizeWidth,
             .snapMaximizeHeight, .snapNextDisplay, .snapPreviousDisplay,
             .snapCycleHalves, .snapCycleThirds, .snapCycleVerticalThirds,
             .snapCycleTwoThirds, .snapCycleQuarters, .undoLastWindowChange,
             .saveWindowPosition, .saveWindowLayout:
            false
        }
    }
}
