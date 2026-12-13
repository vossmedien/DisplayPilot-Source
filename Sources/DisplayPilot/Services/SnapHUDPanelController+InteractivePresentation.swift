import AppKit
import QuartzCore

@MainActor
extension SnapHUDPanelController {
    func presentPreparedInteractivePanel(_ panel: NSPanel, pointerLocation: CGPoint) {
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panel.displayIfNeeded()
        DisplayPilotPerformanceTracer.event("Window-Shake-HUD-Ordered")
        updateInteractive(pointerLocation: pointerLocation)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.10
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
    }

    func dismissInteractivePanelIfNeeded() -> Bool {
        guard interactiveSession.presentation != nil, let panel, panel.isVisible else { return false }
        interactivePresentationGeneration &+= 1
        let generation = interactivePresentationGeneration
        interactiveSession.beginDismissal()
        panel.ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.10
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self, weak panel] in
            MainActor.assumeIsolated {
                guard let self, self.interactivePresentationGeneration == generation else { return }
                panel?.orderOut(nil)
                panel?.alphaValue = 1
                panel?.ignoresMouseEvents = false
                self.endInteractiveSession()
            }
        }
        return true
    }

    func installInteractiveEscapeMonitor() {
        interactiveEscapeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return }
            Task { @MainActor [weak self] in self?.cancelInteractive() }
        }
    }
}
