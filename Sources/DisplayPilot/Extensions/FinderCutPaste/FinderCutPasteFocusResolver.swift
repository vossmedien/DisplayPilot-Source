import AppKit
import ApplicationServices
import Foundation

protocol FinderCutPasteContextResolving: Sendable {
    @MainActor
    func startMonitoring()
    @MainActor
    func stopMonitoring()
    func currentFinderProcessIdentifier() -> pid_t?
    func focusedSnapshot() -> FinderCutPasteFocusSnapshot
}

extension FinderCutPasteContextResolving {
    @MainActor func startMonitoring() {}
    @MainActor func stopMonitoring() {}
}

enum FinderCutPasteFocusPolicy {
    static let finderBundleIdentifier = "com.apple.finder"

    private static let editableRoles: Set<String> = [
        "AXTextField", "AXTextArea", "AXComboBox"
    ]
    private static let finderContentRoles: Set<String> = [
        "AXApplication", "AXBrowser", "AXButton", "AXCell", "AXGroup", "AXImage",
        "AXList", "AXOutline", "AXRow", "AXScrollArea", "AXSplitGroup", "AXStaticText",
        "AXTable", "AXToolbar", "AXWindow"
    ]

    static func classify(
        role: String?,
        subrole: String?,
        isValueSettable: Bool?
    ) -> FinderCutPasteFocusContext {
        guard let role, !role.isEmpty else { return .unknown }
        if editableRoles.contains(role) ||
            subrole?.localizedCaseInsensitiveContains("search") == true ||
            isValueSettable == true {
            return .editableText
        }
        return finderContentRoles.contains(role) ? .finderContent : .unknown
    }
}

final class NativeFinderCutPasteContextResolver: FinderCutPasteContextResolving, @unchecked Sendable {
    private let messagingTimeout: Float
    private let digester: FinderCutPasteSessionDigester
    private let lock = NSLock()
    private var finderProcessIdentifier: pid_t?
    private var activationObserver: NSObjectProtocol?

    init(
        messagingTimeout: Float = 0.02,
        digester: FinderCutPasteSessionDigester = FinderCutPasteSessionDigester()
    ) {
        self.messagingTimeout = messagingTimeout
        self.digester = digester
    }

    @MainActor
    func startMonitoring() {
        updateFrontmostApplication(NSWorkspace.shared.frontmostApplication)
        guard activationObserver == nil else { return }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                as? NSRunningApplication
            self?.updateFrontmostApplication(application)
        }
    }

    @MainActor
    func stopMonitoring() {
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
            self.activationObserver = nil
        }
        updateFrontmostApplication(nil)
    }

    func currentFinderProcessIdentifier() -> pid_t? {
        finderPID()
    }

    func focusedSnapshot() -> FinderCutPasteFocusSnapshot {
        guard let finderProcessIdentifier = finderPID() else { return .outsideFinder }

        let application = AXUIElementCreateApplication(finderProcessIdentifier)
        _ = AXUIElementSetMessagingTimeout(application, messagingTimeout)
        var focusedValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            application,
            kAXFocusedUIElementAttribute as CFString,
            &focusedValue
        ) == .success,
        let focusedElement = AXTypeSafety.element(from: focusedValue),
        let role = copyString(focusedElement, attribute: kAXRoleAttribute)
        else {
            return unresolvedSnapshot(processIdentifier: finderProcessIdentifier)
        }

        let subrole = copyString(focusedElement, attribute: kAXSubroleAttribute)
        let isSettable = isValueSettable(focusedElement)
        let context = FinderCutPasteFocusPolicy.classify(
            role: role,
            subrole: subrole,
            isValueSettable: isSettable
        )
        return FinderCutPasteFocusSnapshot(
            context: context,
            finderProcessIdentifier: finderProcessIdentifier,
            fingerprint: digester.focusFingerprint(
                processIdentifier: finderProcessIdentifier,
                role: role,
                subrole: subrole,
                isValueSettable: isSettable,
                elementIdentity: CFHash(focusedElement)
            ),
            selectionDigest: context == .finderContent
                ? digester.fileSetDigest(
                    urls: FinderCutPasteAXSelectionReader().selectedFileURLs(
                        startingAt: focusedElement
                    )
                )
                : nil
        )
    }

    private func unresolvedSnapshot(processIdentifier: pid_t) -> FinderCutPasteFocusSnapshot {
        FinderCutPasteFocusSnapshot(
            context: .unknown,
            finderProcessIdentifier: processIdentifier,
            fingerprint: nil,
            selectionDigest: nil
        )
    }

    private func copyString(_ element: AXUIElement, attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }

    private func isValueSettable(_ element: AXUIElement) -> Bool? {
        var settable = DarwinBoolean(false)
        let result = AXUIElementIsAttributeSettable(
            element,
            kAXValueAttribute as CFString,
            &settable
        )
        return result == .success ? settable.boolValue : nil
    }

    private func finderPID() -> pid_t? {
        lock.lock()
        defer { lock.unlock() }
        return finderProcessIdentifier
    }

    private func updateFrontmostApplication(_ application: NSRunningApplication?) {
        let processIdentifier = application?.bundleIdentifier ==
            FinderCutPasteFocusPolicy.finderBundleIdentifier
            ? application?.processIdentifier
            : nil
        lock.lock()
        finderProcessIdentifier = processIdentifier
        lock.unlock()
    }
}
