import SwiftUI

struct SnapHUDView: View {
    @ObservedObject var windowLayoutStore: WindowLayoutStore
    let displayItems: [WindowDisplayTransferItem]
    let shortcut: AppHotKey
    let target: WindowActionTarget?
    let targetSpaceItems: [WindowSpaceTransferItem]
    let canUndoTarget: Bool
    let tabGroupContext: WindowTabGroupHUDContext?
    let onMoveToDisplay: (WindowDisplayTransferItem) -> Void
    let onMoveToSpace: ((WindowSpaceTransferItem) -> Void)?
    let onSnapTarget: ((WindowSnapAction) -> Void)?
    let onUndoTarget: (() -> Void)?
    let onApplyTargetPreset: ((WindowSnapPreset) -> Void)?
    let onCaptureTargetPreset: (() -> Void)?
    let onApplyTargetState: ((WindowTargetStateAction) -> Void)?
    let onOpenSettings: () -> Void
    let onClose: () -> Void

    init(
        windowLayoutStore: WindowLayoutStore,
        displayItems: [WindowDisplayTransferItem],
        shortcut: AppHotKey,
        target: WindowActionTarget? = nil,
        targetSpaceItems: [WindowSpaceTransferItem] = [],
        canUndoTarget: Bool = false,
        tabGroupContext: WindowTabGroupHUDContext? = nil,
        onMoveToDisplay: @escaping (WindowDisplayTransferItem) -> Void,
        onMoveToSpace: ((WindowSpaceTransferItem) -> Void)? = nil,
        onSnapTarget: ((WindowSnapAction) -> Void)? = nil,
        onUndoTarget: (() -> Void)? = nil,
        onApplyTargetPreset: ((WindowSnapPreset) -> Void)? = nil,
        onCaptureTargetPreset: (() -> Void)? = nil,
        onApplyTargetState: ((WindowTargetStateAction) -> Void)? = nil,
        onOpenSettings: @escaping () -> Void,
        onClose: @escaping () -> Void
    ) {
        self.windowLayoutStore = windowLayoutStore
        self.displayItems = displayItems
        self.shortcut = shortcut
        self.target = target
        self.targetSpaceItems = targetSpaceItems
        self.canUndoTarget = canUndoTarget
        self.tabGroupContext = tabGroupContext
        self.onMoveToDisplay = onMoveToDisplay
        self.onMoveToSpace = onMoveToSpace
        self.onSnapTarget = onSnapTarget
        self.onUndoTarget = onUndoTarget
        self.onApplyTargetPreset = onApplyTargetPreset
        self.onCaptureTargetPreset = onCaptureTargetPreset
        self.onApplyTargetState = onApplyTargetState
        self.onOpenSettings = onOpenSettings
        self.onClose = onClose
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            permissionWarning

            WindowSnapSpatialCanvas(isDisabled: controlsDisabled) { action in
                apply(action)
            }

            actionBar

            statusLine
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(.white.opacity(0.2), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.24), radius: 20, x: 0, y: 12)
    }

    private var header: some View {
        HStack(spacing: 9) {
            if let bundleIdentifier = target?.bundleIdentifier ?? windowLayoutStore.focusedApplicationBundleIdentifier {
                AppIconView(bundleIdentifier: bundleIdentifier, size: 24)
            } else {
                Image(systemName: "macwindow")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 24, height: 24)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(target?.displayTitle ?? windowLayoutStore.focusedApplicationName ?? L10n.string(
                    "windows.snapHUD.title",
                    "Fenster ausrichten"
                ))
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)

                Text(target == nil
                    ? L10n.string("windows.snap.target", "Fokussiertes Fenster")
                    : L10n.string("windows.snap.target.selected", "Ausgewähltes Fenster"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Text(shortcut.displayTitle)
                .font(.caption2.monospaced().weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(.thinMaterial, in: Capsule())

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.glass)
            .controlSize(.small)
            .help(L10n.string("common.close", "Schließen"))
        }
    }

    private var actionBar: some View {
        HStack(spacing: 7) {
            Button {
                if let onUndoTarget {
                    onUndoTarget()
                } else {
                    Task { _ = await windowLayoutStore.undoLastFocusedWindowChangeAwaitingCompletion() }
                }
            } label: {
                Label(
                    L10n.string("windows.undo", "Rückgängig"),
                    systemImage: "arrow.uturn.backward"
                )
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 28)
            }
            .buttonStyle(.glass)
            .disabled(
                controlsDisabled ||
                    (target == nil
                        ? !windowLayoutStore.canUndoFocusedWindowChange
                        : !canUndoTarget)
            )
            .help(L10n.string("windows.snapHUD.undo", "Letzte Fensterposition wiederherstellen"))

            WindowDisplayTransferMenu(
                items: displayItems,
                isDisabled: controlsDisabled,
                onSelect: onMoveToDisplay
            )

            if resolvedSpaceItems.count > 1 {
                WindowSpaceTransferMenu(
                    items: resolvedSpaceItems,
                    isDisabled: controlsDisabled
                ) { item in
                    if let onMoveToSpace {
                        onMoveToSpace(item)
                    } else {
                        windowLayoutStore.moveFocusedWindow(toSpace: item.reference)
                        onClose()
                    }
                }
            }
            if let tabGroupContext { WindowTabGroupMenu(context: tabGroupContext, isDisabled: controlsDisabled) }
            WindowSnapMoreMenu(
                customPresets: windowLayoutStore.customSnapPresets,
                isDisabled: controlsDisabled,
                onApplyAction: apply,
                onApplyPreset: apply,
                onCapturePreset: {
                    if let onCaptureTargetPreset {
                        onCaptureTargetPreset()
                    } else {
                        windowLayoutStore.captureFocusedWindowSnapPreset()
                    }
                },
                onApplyTargetState: target == nil ? nil : onApplyTargetState,
                onOpenSettings: onOpenSettings
            )
        }
    }
    @ViewBuilder
    private var permissionWarning: some View {
        if !windowLayoutStore.hasAccessibilityPermission {
            HStack(spacing: 8) {
                Image(systemName: "accessibility")
                    .foregroundStyle(.yellow)
                Text(WindowRecoveryError.accessibilityPermissionRequired.localizedDescription)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                Spacer(minLength: 4)
                Button(L10n.string("permissions.open", "Erlauben")) {
                    windowLayoutStore.requestAccessibilityPermission()
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            }
            .padding(8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        } else if target == nil, windowLayoutStore.focusedApplicationName == nil {
            Label(
                L10n.string(
                    "windows.target.noneFocused",
                    "Aktiviere zuerst ein externes Fenster."
                ),
                systemImage: "exclamationmark.triangle"
            )
            .font(.caption2)
            .foregroundStyle(.orange)
            .padding(8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    @ViewBuilder
    private var statusLine: some View {
        if let error = windowLayoutStore.lastError {
            Text(error)
                .font(.caption2)
                .foregroundStyle(.red)
                .lineLimit(2)
        } else if let message = windowLayoutStore.lastMessage {
            Text(message)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
    }

    private var controlsDisabled: Bool {
        windowLayoutStore.isWorking ||
            !windowLayoutStore.hasAccessibilityPermission ||
            (target == nil && windowLayoutStore.focusedApplicationName == nil)
    }
}
