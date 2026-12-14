import SwiftUI

extension WindowLayoutSettingsSection {
    var snapActions: some View {
        VStack(alignment: .leading, spacing: 8) {
            focusedWindowTargetStatus

            FocusedWindowToolStrip(
                actions: focusedWindowToolActions,
                isWorking: windowLayoutStore.isWorking,
                canUndo: windowLayoutStore.canUndoFocusedWindowChange,
                isTargetAvailable: hasFocusedWindowTarget
            ) { action in
                performFocusedWindowTool(action)
            } onCreateShortcutTemplates: {
                automationStore.addWindowSnapShortcutTemplates()
            }

            if windowLayoutStore.canPerformWindowManagementActions {
                Divider()

                WindowSnapActionPalette(
                    isDisabled: windowLayoutStore.isWorking || !hasFocusedWindowTarget
                ) { action in
                    Task { _ = await windowLayoutStore.snapFocusedWindowAwaitingCompletion(action) }
                }

                WindowSnapGridPicker(
                    presets: WindowSnapGridPreset.defaultThreeByThree,
                    areaPresets: WindowSnapGridPreset.defaultThreeByThreeAreas,
                    isDisabled: windowLayoutStore.isWorking || !hasFocusedWindowTarget
                ) { gridPreset in
                    Task { _ = await windowLayoutStore.applyCustomSnapPresetAwaitingCompletion(gridPreset.preset) }
                }
            }

            WindowCustomSnapPresetControls(
                windowLayoutStore: windowLayoutStore,
                automationStore: automationStore,
                isTargetAvailable: hasFocusedWindowTarget,
                allowsWindowManagementActions: windowLayoutStore.canPerformWindowManagementActions
            )
            .padding(.top, 4)
        }
    }

    @ViewBuilder
    private var focusedWindowTargetStatus: some View {
        if let applicationName = windowLayoutStore.focusedApplicationName {
            Label(
                L10n.format(
                    "windows.settings.target.bound",
                    "Fensterziel: %@",
                    applicationName
                ),
                systemImage: "scope"
            )
            .font(.caption.weight(.semibold))
            .foregroundStyle(.green)
        } else {
            Label(
                L10n.string(
                    "windows.settings.target.missing",
                    "Kein externes Fenster sicher gebunden. Öffne die Fenster-Einstellungen aus dem Menüleisten-Popover oder Snap-HUD der Ziel-App."
                ),
                systemImage: "exclamationmark.triangle"
            )
            .font(.caption)
            .foregroundStyle(.orange)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var hasFocusedWindowTarget: Bool {
        windowLayoutStore.focusedApplicationName != nil
    }

    private var focusedWindowToolActions: [FocusedWindowToolAction] {
        guard !windowLayoutStore.canPerformWindowManagementActions else {
            return FocusedWindowToolAction.recommended
        }
        return FocusedWindowToolAction.recommended.filter { $0.kind == .undoLastChange }
    }

    private func performFocusedWindowTool(_ action: FocusedWindowToolAction) {
        switch action.kind {
        case .snap(let snapAction):
            Task { _ = await windowLayoutStore.snapFocusedWindowAwaitingCompletion(snapAction) }
        case .undoLastChange:
            Task { _ = await windowLayoutStore.undoLastFocusedWindowChangeAwaitingCompletion() }
        }
    }
}
