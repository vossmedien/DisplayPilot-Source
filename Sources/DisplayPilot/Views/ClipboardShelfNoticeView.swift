import SwiftUI

struct ClipboardShelfNoticeView: View {
    let notice: ClipboardShelfNotice?

    var body: some View {
        if let notice {
            Label(title(for: notice), systemImage: icon(for: notice))
                .font(.caption)
                .foregroundStyle(isFailure(notice) ? .red : .primary)
                .lineLimit(2)
                .padding(.horizontal, 12)
                .frame(minHeight: 30)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
        }
    }

    private func title(for notice: ClipboardShelfNotice) -> String {
        switch notice {
        case .copied: L10n.string("clipboard.shelf.copied", "Kopiert")
        case .copiedBecausePastePermissionIsMissing:
            L10n.string("clipboard.shelf.permissionFallback", "Kopiert. Direktes Einsetzen benötigt Bedienungshilfen-Zugriff.")
        case .copiedBecauseDestinationFocusFailed:
            L10n.string("clipboard.shelf.focusFallback", "Kopiert. Bitte mit ⌘V einsetzen.")
        case .pasteFailed: L10n.string("clipboard.shelf.pasteFailed", "Einsetzen fehlgeschlagen")
        case .savedSnippet: L10n.string("clipboard.shelf.savedSnippet", "Als Snippet gesichert")
        case .deleted: L10n.string("clipboard.shelf.deleted", "Gelöscht")
        case .organizationUpdated: L10n.string("clipboard.shelf.organizationUpdated", "Zuordnung aktualisiert")
        case .movedToProtectedArea:
            L10n.string("clipboard.shelf.movedToProtectedArea", "In den geschützten Bereich verschoben")
        case .movedToProtectedAreaAsPlainText:
            L10n.string(
                "clipboard.shelf.movedToProtectedAreaAsPlainText",
                "Als reiner Text in den geschützten Bereich verschoben"
            )
        case .movedToHistory:
            L10n.string("clipboard.shelf.movedToHistory", "In den Verlauf verschoben")
        case .actionFailedWithReason(let message):
            message
        case .snippetUnavailable:
            L10n.string("clipboard.shelf.snippetUnavailable", "Dieser Inhalt kann nicht als Text-Snippet gesichert werden.")
        case .actionFailed: L10n.string("clipboard.shelf.actionFailed", "Aktion fehlgeschlagen")
        }
    }

    private func icon(for notice: ClipboardShelfNotice) -> String {
        isFailure(notice) ? "exclamationmark.triangle" : "checkmark"
    }

    private func isFailure(_ notice: ClipboardShelfNotice) -> Bool {
        switch notice {
        case .pasteFailed, .actionFailed, .snippetUnavailable, .actionFailedWithReason:
            true
        default:
            false
        }
    }
}
