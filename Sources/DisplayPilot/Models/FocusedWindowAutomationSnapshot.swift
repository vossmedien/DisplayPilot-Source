import CoreGraphics
import Foundation

struct FocusedWindowAutomationSnapshot: Equatable, Sendable {
    let processIdentifier: pid_t
    let bundleIdentifier: String?
    let windowTitleHash: String
    let stableKey: String

    init(
        processIdentifier: pid_t,
        bundleIdentifier: String?,
        windowTitle: String,
        frame: CGRect?
    ) {
        let normalizedBundleIdentifier = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines)
        let frameText = frame.map {
            "\($0.origin.x.rounded())-\($0.origin.y.rounded())-\($0.size.width.rounded())-\($0.size.height.rounded())"
        } ?? "noframe"
        let titleHash = WindowRecoveryService.stableTitleHash(windowTitle)

        self.processIdentifier = processIdentifier
        self.bundleIdentifier = normalizedBundleIdentifier?.isEmpty == true ? nil : normalizedBundleIdentifier
        self.windowTitleHash = titleHash
        self.stableKey = WindowRecoveryService.stableTitleHash("\(processIdentifier)-\(titleHash)-\(frameText)")
    }
}

@MainActor
protocol FocusedWindowAutomationProviding: AnyObject {
    func focusedWindowSnapshot() -> FocusedWindowAutomationSnapshot?
}
