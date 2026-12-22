import AppKit
import Foundation

@MainActor
final class ClipboardURLCleanCoordinator: ObservableObject {
    @Published var isPresented = false
    @Published private(set) var preview: ClipboardURLCleanPreview?
    @Published private(set) var isApplying = false
    @Published private(set) var canUndo = false
    @Published private(set) var message: String?
    @Published private(set) var error: String?

    private let settingsStore: DisplayPilotSettingsStore
    private let sanitizer: ClipboardURLSanitizer
    private let pasteboard: NSPasteboard
    private let transaction: SmartPastePasteboardTransaction
    private var previousSnapshot: SmartPastePasteboardSnapshot?
    private var appliedChangeCount: Int?

    init(
        settingsStore: DisplayPilotSettingsStore,
        sanitizer: ClipboardURLSanitizer = ClipboardURLSanitizer(),
        pasteboard: NSPasteboard = .general
    ) {
        self.settingsStore = settingsStore
        self.sanitizer = sanitizer
        self.pasteboard = pasteboard
        self.transaction = SmartPastePasteboardTransaction(pasteboard: pasteboard)
    }

    @discardableResult
    func presentCurrentClipboard() -> Bool {
        guard let text = pasteboard.string(forType: .string) else {
            error = L10n.string(
                "clipboard.cleanURL.error.noURL",
                "Die System-Zwischenablage enthält keine Web-URL."
            )
            return false
        }
        return present(text: text, sourceChangeCount: pasteboard.changeCount)
    }

    @discardableResult
    func present(text: String, sourceChangeCount: Int? = nil) -> Bool {
        resetUndo()
        let result = sanitizer.sanitize(
            text,
            excludedDomains: settingsStore.settings.clipboard.hygiene.cleanURLExcludedDomains
        )
        // Even previews sourced from history or a context menu remember the
        // current system pasteboard generation. Applying later must never
        // overwrite a newer user copy.
        preview = ClipboardURLCleanPreview(
            result: result,
            sourceChangeCount: sourceChangeCount ?? pasteboard.changeCount
        )
        message = statusMessage(for: result.status)
        error = nil
        isPresented = true
        return true
    }

    func cancel() {
        isApplying = false
        isPresented = false
        preview = nil
        message = nil
        error = nil
        resetUndo()
    }

    func applyCleanedURL() {
        guard !isApplying, let preview, preview.result.didChange else { return }
        let snapshot: SmartPastePasteboardSnapshot
        do {
            snapshot = try transaction.snapshot(maximumBytes: 20 * 1_024 * 1_024)
        } catch {
            self.error = L10n.string(
                "clipboard.cleanURL.error.copy",
                "Die bereinigte URL konnte nicht kopiert werden."
            )
            return
        }
        let expectedChangeCount = preview.sourceChangeCount ?? snapshot.changeCount
        guard let newChangeCount = transaction.replaceText(
            preview.result.cleaned,
            replacing: preview.result.original,
            ifCurrentChangeCount: expectedChangeCount
        ) else {
            error = L10n.string(
                "clipboard.cleanURL.error.changed",
                "Die Zwischenablage hat sich seit der Vorschau geändert. Bitte öffne Clean URL erneut."
            )
            return
        }

        isApplying = true
        error = nil
        message = nil
        previousSnapshot = snapshot
        appliedChangeCount = newChangeCount
        canUndo = true
        message = L10n.string(
            "clipboard.cleanURL.copied.undoAvailable",
            "Bereinigte URL kopiert. Die vorherige Zwischenablage kann rückgängig gemacht werden."
        )
        isApplying = false
    }

    func undo() {
        guard canUndo,
              let previousSnapshot,
              let appliedChangeCount
        else { return }
        guard transaction.restore(previousSnapshot, ifCurrentChangeCount: appliedChangeCount) else {
            resetUndo()
            error = L10n.string(
                "clipboard.cleanURL.error.undoChanged",
                "Rückgängig wurde abgebrochen, weil sich die Zwischenablage inzwischen geändert hat."
            )
            return
        }
        resetUndo()
        message = L10n.string("clipboard.cleanURL.undone", "Vorherige Zwischenablage wiederhergestellt.")
        error = nil
    }

    private func resetUndo() {
        previousSnapshot = nil
        appliedChangeCount = nil
        canUndo = false
    }

    private func statusMessage(for status: ClipboardURLSanitizationStatus) -> String? {
        switch status {
        case .cleaned: nil
        case .unchanged:
            L10n.string("clipboard.cleanURL.status.unchanged", "Diese URL enthält keine bekannten Tracking-Parameter.")
        case .invalid:
            L10n.string("clipboard.cleanURL.status.invalid", "Der Text ist keine unterstützte HTTP- oder HTTPS-URL.")
        case .excludedDomain:
            L10n.string("clipboard.cleanURL.status.excluded", "Diese Domain ist in den Clean-URL-Ausnahmen eingetragen.")
        case .protectedLink:
            L10n.string(
                "clipboard.cleanURL.status.protected",
                "Der Link enthält Signatur-, Login-, Session- oder Checkout-Daten und wird nicht verändert."
            )
        }
    }
}
