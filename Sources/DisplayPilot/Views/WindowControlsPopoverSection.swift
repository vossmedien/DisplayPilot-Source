import SwiftUI

struct WindowControlsPopoverSection: View {
    @ObservedObject var windowRecoveryStore: WindowRecoveryStore
    @ObservedObject var windowLayoutStore: WindowLayoutStore
    let targetDisplayID: () -> UInt32?
    let displaySnapshot: () -> DisplaySnapshot
    let displayName: (DisplayConnection) -> String
    let onOpenWindowSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !windowRecoveryStore.hasAccessibilityPermission {
                WindowPermissionInlineWarning {
                    windowRecoveryStore.requestAccessibilityPermission()
                }
            }

            focusedWindowHeader

            if windowLayoutStore.canPerformWindowManagementActions {
                snapSection

                if displayTransferItems.count > 1 {
                    WindowDisplayTransferRow(
                        items: displayTransferItems,
                        isDisabled: snapControlsDisabled
                    ) { item in
                        Task { _ = await windowLayoutStore.moveFocusedWindowAwaitingCompletion(toDisplayID: item.displayKey) }
                    }
                }

                if windowLayoutStore.focusedWindowSpaceItems.count > 1 {
                    WindowSpaceTransferRow(
                        items: windowLayoutStore.focusedWindowSpaceItems,
                        isDisabled: snapControlsDisabled
                    ) { item in
                        windowLayoutStore.moveFocusedWindow(toSpace: item.reference)
                    }
                }
            }

            undoAction
            Divider()

            WindowRecoveryQuickActions(
                canRecover: !recoveryControlsDisabled,
                canRestore: !recoveryControlsDisabled && windowRecoveryStore.restorableWindowCount > 0,
                restoredWindowCount: windowRecoveryStore.restorableWindowCount,
                onRecover: {
                    windowRecoveryStore.recoverWindows(targetDisplayID: targetDisplayID())
                },
                onRestore: {
                    windowRecoveryStore.restoreWindows()
                }
            )

            if windowLayoutStore.canPerformWindowLayoutActions {
                WindowRecentLayoutStrip(
                    snapshots: recentLayouts,
                    selectedSnapshotID: windowLayoutStore.selectedSnapshotID,
                    isDisabled: layoutControlsDisabled,
                    onApply: { snapshot in
                        windowLayoutStore.restoreSnapshot(
                            withID: snapshot.id,
                            displaySnapshot: displaySnapshot()
                        )
                    },
                    onOpenSettings: onOpenWindowSettings
                )
            }

            statusMessages
        }
    }

    private var focusedWindowHeader: some View {
        HStack(spacing: 8) {
            if let bundleIdentifier = windowLayoutStore.focusedApplicationBundleIdentifier {
                AppIconView(bundleIdentifier: bundleIdentifier, size: 20)
            } else {
                Image(systemName: "macwindow")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 20)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(windowLayoutStore.focusedApplicationName ?? L10n.string(
                    "windows.snap.title",
                    "Fokussiertes Fenster"
                ))
                .font(.caption.weight(.semibold))

                Text(windowLayoutStore.focusedApplicationName != nil
                     ? L10n.string("windows.snap.target", "Fokussiertes Fenster")
                     : L10n.string(
                        "windows.target.noneFocused",
                        "Aktiviere zuerst ein externes Fenster."
                     ))
                .font(.caption2)
                .foregroundStyle(
                    windowLayoutStore.focusedApplicationName != nil ? Color.secondary : Color.orange
                )
            }

            Spacer()

            Label(targetDisplayTitle, systemImage: targetDisplayIsBuiltIn ? "laptopcomputer" : "display")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var snapSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Text(L10n.string("windows.snap.position", "Position"))
                    .font(.caption.weight(.semibold))

                Spacer()

                Button {
                    Task { _ = await windowLayoutStore.snapFocusedWindowAwaitingCompletion(.maximize) }
                } label: {
                    Image(systemName: WindowSnapAction.maximize.symbolName)
                        .frame(width: 22, height: 20)
                }
                .buttonStyle(.glass)
                .disabled(snapControlsDisabled)
                .help(WindowSnapAction.maximize.title)

                WindowSnapMoreMenu(
                    customPresets: windowLayoutStore.customSnapPresets,
                    isDisabled: snapControlsDisabled,
                    onApplyAction: { action in Task { _ = await windowLayoutStore.snapFocusedWindowAwaitingCompletion(action) } },
                    onApplyPreset: { preset in Task { _ = await windowLayoutStore.applyCustomSnapPresetAwaitingCompletion(preset) } },
                    onCapturePreset: {
                        windowLayoutStore.captureFocusedWindowSnapPreset()
                    },
                    onOpenSettings: onOpenWindowSettings
                )
            }

            WindowSnapSpatialCanvas(isDisabled: snapControlsDisabled) { action in
                Task { _ = await windowLayoutStore.snapFocusedWindowAwaitingCompletion(action) }
            }
        }
    }

    private var undoAction: some View {
        Button {
            Task { _ = await windowLayoutStore.undoLastFocusedWindowChangeAwaitingCompletion() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.uturn.backward")
                    .font(.system(size: 13, weight: .semibold))
                Text(L10n.string("windows.undo", "Rückgängig"))
                    .font(.caption.weight(.semibold))
                Spacer()
                Text(L10n.string("windows.undo.lastChange", "Letzte Änderung"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 30)
            .padding(.horizontal, 9)
        }
        .buttonStyle(.glass)
        .disabled(recoveryControlsDisabled || !windowLayoutStore.canUndoFocusedWindowChange)
        .help(L10n.string(
            "windows.undo.help",
            "Letzte Fenster-Snap- oder Display-Wechsel-Aktion rückgängig machen."
        ))
    }

    private var displayTransferItems: [WindowDisplayTransferItem] {
        activeDisplayConnections.map { connection in
            WindowDisplayTransferItem(
                displayKey: connection.key,
                title: displayName(connection),
                isBuiltIn: connection.isBuiltIn,
                isSelected: connection.displayID == targetDisplayID()
            )
        }
    }

    private var activeDisplayConnections: [DisplayConnection] {
        displaySnapshot().displays
            .filter(\.isWorkspaceActive)
            .sorted { lhs, rhs in
                if lhs.isBuiltIn != rhs.isBuiltIn {
                    return lhs.isBuiltIn
                }
                return lhs.frame.minX < rhs.frame.minX
            }
    }

    private var targetDisplayItem: WindowDisplayTransferItem? {
        displayTransferItems.first(where: \.isSelected) ?? displayTransferItems.first
    }

    private var targetDisplayTitle: String {
        targetDisplayItem?.title ?? L10n.string("windows.display.current", "Dieses Display")
    }

    private var targetDisplayIsBuiltIn: Bool {
        targetDisplayItem?.isBuiltIn ?? false
    }

    private var recentLayouts: [WindowLayoutSnapshot] {
        windowLayoutStore.snapshots.sorted { $0.capturedAt > $1.capturedAt }
    }

    private var snapControlsDisabled: Bool {
        recoveryControlsDisabled ||
            !windowLayoutStore.canPerformWindowManagementActions
    }

    private var layoutControlsDisabled: Bool {
        recoveryControlsDisabled ||
            !windowLayoutStore.canPerformWindowLayoutActions
    }

    private var recoveryControlsDisabled: Bool {
        windowLayoutStore.isWorking ||
            !windowRecoveryStore.hasAccessibilityPermission ||
            windowLayoutStore.focusedApplicationName == nil
    }

}
