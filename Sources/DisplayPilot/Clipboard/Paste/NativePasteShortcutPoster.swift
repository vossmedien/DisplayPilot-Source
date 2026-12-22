import AppKit
import CoreGraphics
import Foundation

@MainActor
final class NativePasteShortcutPoster: ClipboardPasteShortcutPosting {
    static var eventPlan: [PasteShortcutEventSpecification] {
        let keyV = KeyboardLayoutCharacterTranslator.shared.commandKeyCode(for: "v", ansi: 9)
        return [
            PasteShortcutEventSpecification(keyCode: keyV, isDown: true, flags: .maskCommand),
            PasteShortcutEventSpecification(keyCode: keyV, isDown: false, flags: .maskCommand)
        ]
    }

    private let menuCommandInvoker: any ClipboardPasteMenuCommandInvoking
    private let eventPoster: any PasteShortcutEventPosting
    private let frontmostProcessIdentifier: @MainActor () -> Int32?
    private let pasteboardChangeCount: @MainActor () -> Int

    init(
        menuCommandInvoker: any ClipboardPasteMenuCommandInvoking = NativePasteMenuCommandInvoker(),
        eventPoster: any PasteShortcutEventPosting = CGPasteShortcutEventPoster(),
        frontmostProcessIdentifier: @escaping @MainActor () -> Int32? = {
            NSWorkspace.shared.frontmostApplication?.processIdentifier
        },
        pasteboardChangeCount: @escaping @MainActor () -> Int = { NSPasteboard.general.changeCount }
    ) {
        self.menuCommandInvoker = menuCommandInvoker
        self.eventPoster = eventPoster
        self.frontmostProcessIdentifier = frontmostProcessIdentifier
        self.pasteboardChangeCount = pasteboardChangeCount
    }

    func postPasteShortcut(to processIdentifier: Int32, preferKeyboardShortcut: Bool) async throws {
        guard CGPasteShortcutEventPoster.canPost(
            to: processIdentifier,
            frontmostProcessIdentifier: frontmostProcessIdentifier()
        ) else {
            throw ClipboardPasteError.destinationFocusFailed
        }
        let changeCount = pasteboardChangeCount()
        if !preferKeyboardShortcut,
           await menuCommandInvoker.invokePaste(in: processIdentifier) {
            return
        }
        try await Task.sleep(for: .milliseconds(160))
        guard CGPasteShortcutEventPoster.canPost(
            to: processIdentifier,
            frontmostProcessIdentifier: frontmostProcessIdentifier()
        ) else {
            throw ClipboardPasteError.destinationFocusFailed
        }
        guard pasteboardChangeCount() == changeCount else {
            throw ClipboardPasteError.pasteboardChangedBeforePaste
        }
        try eventPoster.post(Self.eventPlan, to: processIdentifier)
    }
}

@MainActor
protocol PasteShortcutEventPosting {
    func post(_ plan: [PasteShortcutEventSpecification], to processIdentifier: Int32) throws
}

@MainActor
struct CGPasteShortcutEventPoster: PasteShortcutEventPosting {
    func post(_ plan: [PasteShortcutEventSpecification], to processIdentifier: Int32) throws {
        guard Self.canPost(
            to: processIdentifier,
            frontmostProcessIdentifier: NSWorkspace.shared.frontmostApplication?.processIdentifier
        ) else {
            throw ClipboardPasteError.destinationFocusFailed
        }
        guard let source = CGEventSource(stateID: .combinedSessionState) else {
            throw ClipboardPasteError.eventCreationFailed
        }
        let events = plan.compactMap { specification -> CGEvent? in
            let event = CGEvent(
                keyboardEventSource: source,
                virtualKey: specification.keyCode,
                keyDown: specification.isDown
            )
            event?.flags = specification.flags
            return event
        }
        guard events.count == plan.count else { throw ClipboardPasteError.eventCreationFailed }
        for event in events {
            guard Self.canPost(
                to: processIdentifier,
                frontmostProcessIdentifier: NSWorkspace.shared.frontmostApplication?.processIdentifier
            ) else {
                throw ClipboardPasteError.destinationFocusFailed
            }
            event.post(tap: .cghidEventTap)
        }
    }

    static func canPost(
        to processIdentifier: Int32,
        frontmostProcessIdentifier: Int32?
    ) -> Bool {
        processIdentifier == frontmostProcessIdentifier
    }
}

struct PasteShortcutEventSpecification: Equatable {
    let keyCode: CGKeyCode
    let isDown: Bool
    let flags: CGEventFlags
}
