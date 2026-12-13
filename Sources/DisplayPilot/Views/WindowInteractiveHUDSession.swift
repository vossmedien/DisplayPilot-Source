import AppKit
import SwiftUI

@MainActor
final class WindowInteractiveHUDSession: ObservableObject {
    struct Presentation {
        let target: WindowActionTarget
        let undoSnapshot: WindowGestureUndoSnapshot
        let displayItems: [WindowDisplayTransferItem]
        let spaceItems: [WindowSpaceTransferItem]
        let isDragging: Bool
        let canUndoTarget: Bool
        let onSnap: (WindowSnapAction) -> Void
        let onMoveToDisplay: (WindowDisplayTransferItem) -> Void
        let onMoveToSpace: (WindowSpaceTransferItem) -> Void
        let onUndo: (() -> Void)?
        let onClose: () -> Void
    }

    @Published private(set) var presentation: Presentation?
    @Published private(set) var highlightedTargetID: String?
    @Published private(set) var isDismissing = false
    private var targetFrames: [String: CGRect] = [:]
    private var pointerOrigin: CGPoint?

    var isActive: Bool { presentation != nil && !isDismissing }

    func prepareForWarmUp() {
        guard let target = WindowActionTarget(
            windowID: 1,
            processIdentifier: max(ProcessInfo.processInfo.processIdentifier, 1),
            bundleIdentifier: Bundle.main.bundleIdentifier ?? "de.vossmedien.displaypilot",
            processGeneration: 1,
            frame: CGRect(x: 0, y: 0, width: 960, height: 640),
            applicationName: "DisplayPilot",
            windowTitle: ""
        ) else { return }

        begin(
            target: target,
            displayItems: [
                WindowDisplayTransferItem(
                    displayKey: "interactive-hud-warmup-display",
                    title: "Display",
                    isBuiltIn: false,
                    isSelected: false
                )
            ],
            spaceItems: [
                WindowSpaceTransferItem(
                    reference: WindowSpaceReference(globalIndex: 0, kind: .user),
                    title: "Space 1",
                    isSelected: false
                )
            ],
            onSnap: { _ in },
            onMoveToDisplay: { _ in },
            onMoveToSpace: { _ in },
            onClose: {}
        )
    }

    func begin(
        target: WindowActionTarget,
        displayItems: [WindowDisplayTransferItem],
        spaceItems: [WindowSpaceTransferItem],
        onSnap: @escaping (WindowSnapAction) -> Void,
        onMoveToDisplay: @escaping (WindowDisplayTransferItem) -> Void,
        onMoveToSpace: @escaping (WindowSpaceTransferItem) -> Void,
        undoSnapshot: WindowGestureUndoSnapshot? = nil,
        isDragging: Bool = true,
        canUndoTarget: Bool = false,
        onUndo: (() -> Void)? = nil,
        onClose: @escaping () -> Void
    ) {
        targetFrames = [:]
        highlightedTargetID = nil
        isDismissing = false
        pointerOrigin = nil
        presentation = Presentation(
            target: target,
            undoSnapshot: undoSnapshot ?? WindowGestureUndoSnapshot(target: target),
            displayItems: displayItems,
            spaceItems: spaceItems,
            isDragging: isDragging,
            canUndoTarget: canUndoTarget,
            onSnap: onSnap,
            onMoveToDisplay: onMoveToDisplay,
            onMoveToSpace: onMoveToSpace,
            onUndo: onUndo,
            onClose: onClose
        )
    }

    func updateTargetFrames(_ frames: [String: CGRect]) {
        targetFrames = frames
    }

    func screenTargetFrames(in panel: NSPanel) -> [String: CGRect] {
        let height = panel.contentView?.bounds.height ?? panel.frame.height
        return targetFrames.mapValues { frame in
            CGRect(origin: panel.convertPoint(toScreen: CGPoint(x: frame.minX, y: height - frame.maxY)),
                   size: frame.size)
        }
    }

    func armPointer(at point: CGPoint) { pointerOrigin = point }

    func highlightTarget(_ id: String?) {
        guard isActive else { return }
        highlightedTargetID = id
    }

    func selectNextTarget(in ids: [String], backwards: Bool) {
        guard isActive, !ids.isEmpty else { return }
        let current = highlightedTargetID.flatMap { ids.firstIndex(of: $0) }
        let next = current.map { ($0 + (backwards ? ids.count - 1 : 1)) % ids.count }
            ?? (backwards ? ids.count - 1 : 0)
        highlightedTargetID = ids[next]
    }

    func updatePointer(screenPoint: CGPoint, panel: NSPanel) {
        guard isActive else { return }
        // Clamping at a display edge can put a target under the initial cursor.
        // Require deliberate travel before arming selection in that case too.
        if let pointerOrigin {
            guard hypot(screenPoint.x - pointerOrigin.x, screenPoint.y - pointerOrigin.y) >= 14 else { return }
            self.pointerOrigin = nil
        }
        let appKitPoint = panel.convertPoint(fromScreen: screenPoint)
        let contentHeight = panel.contentView?.bounds.height ?? panel.frame.height
        let localPoint = CGPoint(x: appKitPoint.x, y: contentHeight - appKitPoint.y)
        let nextTargetID = targetFrames
            .filter { WindowDragSnapOverlayLayout.radialTargetContains(localPoint, frame: $0.value) }
            .min { lhs, rhs in
                lhs.value.width * lhs.value.height < rhs.value.width * rhs.value.height
            }?
            .key
        guard nextTargetID != highlightedTargetID else { return }
        highlightedTargetID = nextTargetID
    }

    func beginDismissal() {
        isDismissing = true
        highlightedTargetID = nil
    }

    func clear() {
        presentation = nil
        highlightedTargetID = nil
        targetFrames = [:]
        pointerOrigin = nil
        isDismissing = false
    }
}
