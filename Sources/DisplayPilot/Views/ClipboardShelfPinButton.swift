import SwiftUI

struct ClipboardShelfPinButton: View {
    let isPinned: Bool
    let isDisabled: Bool
    let accessibilityIdentifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isPinned ? "pin.fill" : "pin")
                .font(.system(size: 12))
                .foregroundStyle(isPinned ? Color.accentColor : Color.secondary)
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .help(actionTitle)
        .accessibilityLabel(actionTitle)
        .accessibilityIdentifier(accessibilityIdentifier)
    }

    private var actionTitle: String {
        isPinned
            ? L10n.string("clipboard.library.item.unpin", "Nicht mehr anheften")
            : L10n.string("clipboard.library.item.pin", "Anheften")
    }
}
