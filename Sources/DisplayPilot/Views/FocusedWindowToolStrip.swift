import SwiftUI

struct FocusedWindowToolStrip: View {
    let actions: [FocusedWindowToolAction]
    let isWorking: Bool
    let canUndo: Bool
    let isTargetAvailable: Bool
    let onPerform: (FocusedWindowToolAction) -> Void
    let onCreateShortcutTemplates: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(L10n.string("windows.tools.title", "Fenster-Werkzeuge"))
                    .font(.caption.weight(.semibold))

                Spacer()

                Button {
                    onCreateShortcutTemplates()
                } label: {
                    Label(
                        L10n.string("windows.tools.shortcuts", "Shortcut-Vorlagen"),
                        systemImage: "keyboard"
                    )
                }
                .buttonStyle(.glass)
                .controlSize(.small)
                .help(L10n.string(
                    "windows.tools.shortcuts.help",
                    "Legt deaktivierte Automation-Vorlagen für alle Fenster-Shortcuts an."
                ))
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 138), spacing: 8)],
                alignment: .leading,
                spacing: 8
            ) {
                ForEach(actions) { action in
                    Button {
                        onPerform(action)
                    } label: {
                        FocusedWindowToolButtonLabel(action: action)
                    }
                    .buttonStyle(.glass)
                    .disabled(
                        !isTargetAvailable ||
                            action.isDisabled(isWorking: isWorking, canUndo: canUndo)
                    )
                    .help(action.detail)
                }
            }
        }
    }
}

private struct FocusedWindowToolButtonLabel: View {
    let action: FocusedWindowToolAction

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: action.symbolName)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 16)

            VStack(alignment: .leading, spacing: 2) {
                Text(action.title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)

                if let shortcut = action.shortcut {
                    Text(shortcut.displayTitle)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 34)
    }
}
