import AppKit
import CoreGraphics

/// Pastes the text of the current pasteboard without its formatting into the
/// frontmost app and puts the original pasteboard back afterwards.
@MainActor
final class PlainTextPasteService {
    struct Environment {
        var isAccessibilityTrusted: @MainActor () -> Bool = {
            SystemPermissionChecker().isAccessibilityTrusted(prompt: false)
        }
        var frontmostProcessIdentifier: @MainActor () -> Int32? = {
            NSWorkspace.shared.frontmostApplication?.processIdentifier
        }
        var areModifiersHeld: @MainActor () -> Bool = {
            !CGEventSource.flagsState(.combinedSessionState)
                .isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate, .maskShift])
        }
        var sleep: @MainActor (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    }

    static let maximumTextBytes = 8 * 1_024 * 1_024
    static let maximumSnapshotBytes = 256 * 1_024 * 1_024

    private let transaction: SmartPastePasteboardTransaction
    private let pasteboard: NSPasteboard
    private let poster: any ClipboardPasteShortcutPosting
    private let feedback: any QuickActionFeedbackPresenting
    private let environment: Environment
    private var pendingLease: SmartPastePasteboardRestoreLease?
    private var generation = 0
    private(set) var isBusy = false

    init(
        feedback: any QuickActionFeedbackPresenting,
        pasteboard: NSPasteboard = .general,
        poster: (any ClipboardPasteShortcutPosting)? = nil,
        environment: Environment = Environment()
    ) {
        self.feedback = feedback
        self.pasteboard = pasteboard
        transaction = SmartPastePasteboardTransaction(pasteboard: pasteboard)
        self.poster = poster ?? NativePasteShortcutPoster(
            pasteboardChangeCount: { pasteboard.changeCount }
        )
        self.environment = environment
    }

    /// `isAllowed` is asked again after every wait, so a lock in between stops the paste.
    func paste(isAllowed: @MainActor () -> Bool = { true }) async {
        // A repeated press while the temporary value is still published would
        // snapshot that value and lose the original.
        guard !isBusy, !isOtherTemporaryWritePending else { return }
        guard environment.isAccessibilityTrusted() else {
            return fail(L10n.string(
                "quickPaste.accessibilityMissing",
                "Erlaube DisplayPilot die Bedienungshilfen, damit es für dich einsetzen kann."
            ))
        }
        isBusy = true
        let current = generation
        defer { isBusy = false }

        var waited = 0
        while environment.areModifiersHeld() {
            guard waited < 50 else {
                return fail(L10n.string("quickPaste.releaseKeys", "Lass die Tasten los und versuch es noch einmal."))
            }
            waited += 1
            await environment.sleep(.milliseconds(30))
        }
        guard current == generation, isAllowed(),
              let processIdentifier = environment.frontmostProcessIdentifier() else { return }

        do {
            let text = try transaction.sourceItems(maximumBytes: Self.maximumTextBytes).sourceText
            let snapshot = try transaction.snapshot(maximumBytes: Self.maximumSnapshotBytes)
            let lease = try transaction.beginTemporaryWrite(
                text, keeping: Self.privacyMarkers(in: snapshot), restoring: snapshot
            )
            pendingLease = lease
            defer { restoreNow() }
            try await poster.postPasteShortcut(
                to: processIdentifier,
                preferKeyboardShortcut: processIdentifier == ProcessInfo.processInfo.processIdentifier
            )
            await environment.sleep(.milliseconds(900))
        } catch SmartPasteError.noText {
            fail(L10n.string("quickPaste.noText", "In der Zwischenablage liegt kein Text."))
        } catch SmartPasteError.inputTooLarge {
            fail(L10n.string("quickPaste.tooLarge", "Der Inhalt ist zu groß zum Einsetzen ohne Formatierung."))
        } catch {
            fail(L10n.string("quickPaste.failed", "Der Text konnte nicht eingesetzt werden."))
        }
    }

    /// Also used on lock and quit: the original must not stay replaced.
    func restoreNow() {
        guard let lease = pendingLease else { return }
        pendingLease = nil
        transaction.restore(lease)
    }

    /// Stops a paste that is still waiting and puts the original back.
    func cancel() {
        generation += 1
        restoreNow()
    }

    func reportBlockedByPasteStack() {
        fail(L10n.string("quickPaste.stackActive", "Solange der Einfüge-Stapel läuft, geht das nicht."))
    }

    private var isOtherTemporaryWritePending: Bool {
        pasteboard.string(forType: ClipboardPasteboardTypes.selfWrite)?.hasPrefix("smart-paste:") == true
    }

    private func fail(_ message: String) {
        feedback.show(
            title: L10n.string("quickPaste.title", "Ohne Formatierung einsetzen"),
            message: message,
            isFailure: true
        )
    }

    private static func privacyMarkers(
        in snapshot: SmartPastePasteboardSnapshot
    ) -> [SmartPastePasteboardSnapshot.Representation] {
        let kept = ClipboardPasteboardTypes.passwordManagerTypes.union([
            ClipboardPasteboardTypes.concealed,
            ClipboardPasteboardTypes.autoGenerated
        ])
        var markers = snapshot.items.joined().filter { kept.contains($0.typeIdentifier) }
        // The plain copy only exists for a moment; other clipboard managers should skip it.
        markers.append(.init(typeIdentifier: ClipboardPasteboardTypes.transient, data: Data()))
        return markers
    }
}
