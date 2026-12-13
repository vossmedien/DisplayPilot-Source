import CoreGraphics
import Foundation

@MainActor
protocol ClipboardCaptureContextResolving: AnyObject, Sendable {
    func context(
        processIdentifier: Int32?,
        bundleIdentifier: String?
    ) async -> ClipboardCaptureContext
}

protocol ClipboardWindowContextReading: Sendable {
    func snapshot(processIdentifier: Int32) async -> ClipboardWindowContextSnapshot?
}

protocol ClipboardDisplayIdentifying: Sendable {
    func displayIdentifier(for frame: CGRect?) async -> String?
}

protocol ClipboardProjectResolving: Sendable {
    func projectContext(bundleIdentifier: String?, windowTitle: String?) -> ClipboardProjectContext?
}
