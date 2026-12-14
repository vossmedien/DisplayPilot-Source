import AppKit
import Combine

@MainActor
extension WindowTabStripPanelController {
    func existingOrCreatePanel() -> NSPanel {
        if let panel { return panel }
        let panel = WindowTabStripPanel(
            contentRect: CGRect(
                x: 0,
                y: 0,
                width: 280,
                height: WindowTabStripLayout.height
            ),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // Keep the strip in the same WindowServer level as the foreign window.
        // Relative ordering then makes it part of that window's visual stack
        // instead of a global floating overlay leaking above unrelated apps.
        panel.level = .normal
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // Let AppKit cache and move the panel shadow with the window. A layer
        // shadow on the content view is re-rasterized while dragging and was a
        // measurable source of visual lag.
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false

        let stripView = WindowTabStripContentView(
            actions: WindowTabStripActions(
                select: { [weak store] groupID, memberID in
                    _ = store?.select(groupID: groupID, memberID: memberID)
                },
                previous: { [weak store] groupID in
                    _ = store?.selectRelative(groupID: groupID, offset: -1)
                },
                next: { [weak store] groupID in
                    _ = store?.selectRelative(groupID: groupID, offset: 1)
                },
                close: { [weak store] groupID, memberID in
                    _ = store?.close(groupID: groupID, memberID: memberID)
                },
                detach: { [weak store] groupID, memberID in
                    _ = store?.detach(groupID: groupID, memberID: memberID)
                },
                tearOff: { [weak panel, weak store] groupID, memberID, point in
                    guard let panel,
                          !panel.frame.insetBy(dx: -12, dy: -12).contains(point)
                    else { return }
                    _ = store?.detach(
                        groupID: groupID,
                        memberID: memberID,
                        dropLocation: point
                    )
                },
                dissolve: { [weak store] groupID in
                    _ = store?.delete(groupID: groupID)
                },
                openSettings: { [weak self] in self?.onOpenSettings() }
            ),
            onPointerPresenceChanged: { [weak self] isInside in
                self?.handlePointerPresenceChanged(isInside)
            },
            onExpandCompactHandle: { [weak self] in
                self?.expandCompactHandle()
            }
        )
        panel.contentView = stripView
        self.stripView = stripView
        self.panel = panel
        return panel
    }
}

