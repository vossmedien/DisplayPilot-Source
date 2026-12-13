import AppKit
import ApplicationServices
import Foundation

@MainActor
final class ClipboardDestinationCaptureService: ClipboardImmediateDestinationCapturing {
    private let workspace: NSWorkspace
    private let permissionChecker: any PermissionChecking
    private let focusedWindowLookup: @Sendable (pid_t) -> UInt32?

    init(
        workspace: NSWorkspace = .shared,
        permissionChecker: any PermissionChecking = SystemPermissionChecker(),
        focusedWindowLookup: @escaping @Sendable (pid_t) -> UInt32? = ClipboardDestinationCaptureService.lookupFocusedWindow
    ) {
        self.workspace = workspace
        self.permissionChecker = permissionChecker
        self.focusedWindowLookup = focusedWindowLookup
    }

    func captureDestination() async -> PasteDestinationContext? {
        guard let destination = await captureBaseDestination() else { return nil }
        return await enrichDestination(destination)
    }

    func captureBaseDestination() async -> PasteDestinationContext? {
        captureBaseDestinationImmediately()
    }

    func captureBaseDestinationImmediately() -> PasteDestinationContext? {
        guard let application = workspace.frontmostApplication else { return nil }
        let isSelf = application.processIdentifier == ProcessInfo.processInfo.processIdentifier
        DisplayPilotLog.clipboard.debug(
            "Clipboard destination captured isSelf=\(isSelf, privacy: .public)"
        )
        return PasteDestinationContext(
            processIdentifier: application.processIdentifier,
            bundleIdentifier: application.bundleIdentifier,
            windowIdentifier: nil,
            displayIdentifier: nil,
            capturedAt: Date()
        )
    }

    func enrichDestination(_ destination: PasteDestinationContext) async -> PasteDestinationContext {
        var enriched = destination
        if enriched.displayIdentifier == nil {
            let cursorRect = CGRect(origin: NSEvent.mouseLocation, size: CGSize(width: 1, height: 1))
            enriched.displayIdentifier = NSScreen.displayPilotBestScreen(for: cursorRect)?.displayPilotPersistentID
        }
        if enriched.windowIdentifier == nil,
           enriched.processIdentifier != ProcessInfo.processInfo.processIdentifier,
           permissionChecker.isAccessibilityTrusted(prompt: false) {
            enriched.windowIdentifier = await Self.resolveFocusedWindowIdentifier(
                processIdentifier: destination.processIdentifier,
                lookup: focusedWindowLookup
            )
        }
        return enriched
    }

    nonisolated static func resolveFocusedWindowIdentifier(
        processIdentifier: pid_t,
        timeoutNanoseconds: UInt64 = 50_000_000,
        lookup: @escaping @Sendable (pid_t) -> UInt32?
    ) async -> UInt32? {
        await withCheckedContinuation { continuation in
            let gate = ClipboardDestinationLookupGate(continuation: continuation)
            ClipboardDestinationLookupScheduler.lookupQueue.async {
                gate.resolve(lookup(processIdentifier))
            }
            StrictDeadlineScheduler.schedule(afterNanoseconds: timeoutNanoseconds) {
                gate.resolve(nil)
            }
        }
    }

    nonisolated private static func lookupFocusedWindow(processIdentifier: pid_t) -> UInt32? {
        let application = AXUIElementCreateApplication(processIdentifier)
        var focusedValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            application,
            kAXFocusedWindowAttribute as CFString,
            &focusedValue
        ) == .success,
        let window = AXTypeSafety.element(from: focusedValue),
        let value = AXWindowHelpers.integer(window, attribute: "AXWindowNumber"),
        value >= 0 else { return nil }
        return UInt32(value)
    }
}

private enum ClipboardDestinationLookupScheduler {
    static let lookupQueue = DispatchQueue(
        label: "de.vossmedien.DisplayPilot.clipboard-destination-lookup",
        qos: .utility,
        attributes: .concurrent
    )
}

private final class ClipboardDestinationLookupGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<UInt32?, Never>?

    init(continuation: CheckedContinuation<UInt32?, Never>) {
        self.continuation = continuation
    }

    func resolve(_ value: UInt32?) {
        let pending = lock.withLock { () -> CheckedContinuation<UInt32?, Never>? in
            defer { continuation = nil }
            return continuation
        }
        pending?.resume(returning: value)
    }
}
