import SwiftUI

struct WindowRecoveryQuickActions: View {
    let canRecover: Bool
    let canRestore: Bool
    let restoredWindowCount: Int
    let onRecover: () -> Void
    let onRestore: () -> Void

    var body: some View {
        HStack(spacing: 7) {
            recoveryButton(
                title: L10n.string("windows.recover", "Fenster holen"),
                detail: L10n.string("windows.recover.shortDetail", "Auf dieses Display"),
                systemImage: "rectangle.portrait.and.arrow.forward",
                isEnabled: canRecover,
                action: onRecover
            )

            recoveryButton(
                title: L10n.string("windows.restore", "Zurückschicken"),
                detail: restoreDetail,
                systemImage: "arrow.uturn.backward",
                isEnabled: canRestore,
                action: onRestore
            )
        }
    }

    private var restoreDetail: String {
        guard restoredWindowCount > 0 else {
            return L10n.string("windows.restore.none", "Noch keine Positionen")
        }

        return L10n.plural(
            "windows.restore.count",
            count: restoredWindowCount,
            zero: "Keine Fenster",
            one: "Ein Fenster",
            other: "%d Fenster"
        )
    }

    private func recoveryButton(
        title: String,
        detail: String,
        systemImage: String,
        isEnabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 22)

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: 42)
            .padding(.horizontal, 9)
        }
        .buttonStyle(.glass)
        .disabled(!isEnabled)
    }
}
