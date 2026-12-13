import AppKit

extension StatusBarController {
    func targetDisplayID(for button: NSStatusBarButton) -> UInt32? {
        displayID(for: button.window?.screen) ?? displayID(containing: NSEvent.mouseLocation)
    }

    private func displayID(containing point: NSPoint) -> UInt32? {
        NSScreen.screens.first { screen in
            NSMouseInRect(point, screen.frame, false)
        }.flatMap(displayID(for:))
    }

    func displayID(for screen: NSScreen?) -> UInt32? {
        guard let number = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        return number.uint32Value
    }
}
