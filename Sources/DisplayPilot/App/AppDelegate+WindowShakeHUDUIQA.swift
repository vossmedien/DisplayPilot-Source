import AppKit
import CoreGraphics
import Foundation

private struct WindowShakeHUDUIQAReceipt: Codable {
    let schemaVersion: Int
    let bundleIdentifier: String
    let succeeded: Bool
    let targetWindowID: CGWindowID?
    let usedWarmPresentation: Bool
    let synchronousPresentationMilliseconds: Double
    let panelFrame: CodableRect?
    let panelIsVisible: Bool
    let settledAlpha: Double?
    var targetFrames: [String: CodableRect] = [:]
    var highlightedTargetID: String?
    var reduceMotion: Bool = false
}

extension AppDelegate {
    func performWindowShakeHUDForUIQA(
        bundleIdentifier: String,
        mode: DisplayPilotUIQAMode
    ) async {
        for _ in 0..<100 where !allowsSessionSensitiveActions {
            try? await Task.sleep(for: .milliseconds(20))
        }

        guard let controller = snapHUDPanelController else {
            writeWindowShakeHUDUIQAReceipt(
                bundleIdentifier: bundleIdentifier,
                mode: mode
            )
            return
        }
        for _ in 0..<60 where !controller.didWarmUpInteractiveHUD {
            try? await Task.sleep(for: .milliseconds(20))
        }

        let requestedTitle = ProcessInfo.processInfo.arguments.first { $0.hasPrefix("--ui-qa-window-shake-title=") }
            .map { String($0.dropFirst("--ui-qa-window-shake-title=".count)) }
        let target = windowTabSeedTargets(bundleIdentifier: bundleIdentifier).first {
            requestedTitle == nil || $0.windowTitle == requestedTitle
        }
        let startedAt = DispatchTime.now().uptimeNanoseconds
        let succeeded = target.map {
            controller.showInteractiveDuringDrag(
                target: $0,
                anchorPoint: CGPoint(
                    x: $0.frameFingerprint.midX,
                    y: $0.frameFingerprint.maxY - 22
                ),
                undoSnapshot: WindowGestureUndoSnapshot(target: $0)
            )
        } ?? false
        let elapsedMilliseconds = Double(
            DispatchTime.now().uptimeNanoseconds - startedAt
        ) / 1_000_000
        try? await Task.sleep(for: .milliseconds(180))

        var receipt = WindowShakeHUDUIQAReceipt(
            schemaVersion: 2,
            bundleIdentifier: bundleIdentifier,
            succeeded: succeeded,
            targetWindowID: target?.windowID,
            usedWarmPresentation: controller.didWarmUpInteractiveHUD,
            synchronousPresentationMilliseconds: elapsedMilliseconds,
            panelFrame: controller.panel.map { CodableRect($0.frame) },
            panelIsVisible: controller.panel?.isVisible == true,
            settledAlpha: controller.panel.map { Double($0.alphaValue) }
        )
        receipt.targetFrames = controller.panel.map {
            controller.interactiveSession.screenTargetFrames(in: $0).mapValues(CodableRect.init)
        } ?? [:]
        receipt.highlightedTargetID = controller.interactiveSession.highlightedTargetID
        receipt.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        writeWindowTabUIQAReceipt(
            receipt,
            named: "window-shake-hud-v1.json",
            mode: mode
        )
    }

    private func writeWindowShakeHUDUIQAReceipt(
        bundleIdentifier: String,
        mode: DisplayPilotUIQAMode
    ) {
        writeWindowTabUIQAReceipt(
            WindowShakeHUDUIQAReceipt(
                schemaVersion: 1,
                bundleIdentifier: bundleIdentifier,
                succeeded: false,
                targetWindowID: nil,
                usedWarmPresentation: false,
                synchronousPresentationMilliseconds: 0,
                panelFrame: nil,
                panelIsVisible: false,
                settledAlpha: nil
            ),
            named: "window-shake-hud-v1.json",
            mode: mode
        )
    }
}
