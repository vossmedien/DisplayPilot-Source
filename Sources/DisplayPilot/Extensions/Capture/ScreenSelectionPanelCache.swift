import AppKit
import CoreGraphics

@MainActor
final class ScreenSelectionPanelCache {
    private struct DisplaySignature: Equatable {
        let displayID: CGDirectDisplayID
        let frame: CGRect
        let scale: CGFloat
    }

    private var cachedSignature: [DisplaySignature] = []
    private var cachedContexts: [ScreenSelectionPanelContext] = []

    func prewarm() {
        _ = contexts(for: .region)
    }

    func purge() {
        cachedContexts.forEach { context in
            context.panel.orderOut(nil)
            context.panel.close()
        }
        cachedContexts.removeAll(keepingCapacity: false)
        cachedSignature.removeAll(keepingCapacity: false)
    }

    func contexts(for mode: ScreenSelectionMode) -> [ScreenSelectionPanelContext] {
        let screens = NSScreen.screens
        let signature = screens.compactMap { screen -> DisplaySignature? in
            guard let displayID = screen.displayPilotDirectDisplayID else { return nil }
            return DisplaySignature(
                displayID: displayID,
                frame: screen.frame,
                scale: screen.backingScaleFactor
            )
        }

        if signature != cachedSignature || cachedContexts.count != signature.count {
            cachedContexts.forEach { $0.panel.orderOut(nil) }
            cachedContexts = screens.compactMap {
                ScreenSelectionPanelFactory.make(for: $0, mode: mode)
            }
            cachedSignature = cachedContexts.count == signature.count ? signature : []
        }

        cachedContexts.forEach { $0.view.prepare(for: mode) }
        return cachedContexts
    }
}
