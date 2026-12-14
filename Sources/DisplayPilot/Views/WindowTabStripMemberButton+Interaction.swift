import AppKit

@MainActor
extension WindowTabStripMemberButton {
    override func mouseDown(with event: NSEvent) {
        let localPoint = convert(event.locationInWindow, from: nil)
        if !closeButton.isHidden, closeButton.frame.contains(localPoint) {
            closeMember()
            return
        }
        guard member.isAvailable, let window else {
            NSSound.beep()
            return
        }
        let initialLocation = window.convertPoint(toScreen: event.locationInWindow)
        var hasCrossedTearOffThreshold = false
        var tearOffPreview: WindowTabStripTearOffPreviewController?
        isPressedForTracking = true
        needsDisplay = true

        while let next = window.nextEvent(
            matching: [.leftMouseDragged, .leftMouseUp],
            until: .distantFuture,
            inMode: .eventTracking,
            dequeue: true
        ) {
            switch next.type {
            case .leftMouseDragged:
                let current = window.convertPoint(toScreen: next.locationInWindow)
                if !hasCrossedTearOffThreshold,
                   WindowTabStripLayout.hasCrossedTearOffThreshold(
                       from: initialLocation,
                       to: current
                   ) {
                    hasCrossedTearOffThreshold = true
                    isPressedForTracking = false
                    needsDisplay = true
                    tearOffPreview = WindowTabStripTearOffPreviewController(
                        member: member,
                        at: current
                    )
                } else if hasCrossedTearOffThreshold {
                    tearOffPreview?.move(to: current)
                }
            case .leftMouseUp:
                tearOffPreview?.close()
                isPressedForTracking = false
                needsDisplay = true
                let dropLocation = window.convertPoint(toScreen: next.locationInWindow)
                if hasCrossedTearOffThreshold ||
                    WindowTabStripLayout.hasCrossedTearOffThreshold(
                        from: initialLocation,
                        to: dropLocation
                    ) {
                    onTearOff(member.id, dropLocation)
                } else {
                    onSelect(member.id)
                }
                return
            default:
                continue
            }
        }
        tearOffPreview?.close()
        isPressedForTracking = false
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 49: // Return, Space
            activateMember()
        default:
            super.keyDown(with: event)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        NSMenu.popUpContextMenu(makeMenu(), with: event, for: self)
    }
}

