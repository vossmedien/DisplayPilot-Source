import SwiftUI

struct QuickPanelView: View {
    @ObservedObject var store: CommandPaletteStore
    let shortcut: AppHotKey
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
            confirmation
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(.white.opacity(0.2), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.25), radius: 24, y: 12)
        .accessibilityElement(children: .contain)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "square.grid.2x2")
                .font(.headline)
                .accessibilityIdentifier("quick-panel")
            VStack(alignment: .leading, spacing: 1) {
                Text(L10n.string("quickPanel.title", "Quick Panel"))
                    .font(.headline)
                Text(L10n.string("quickPanel.dragHint", "Am Hintergrund frei verschieben"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if store.isSearching { ProgressView().controlSize(.small) }
            Text(shortcut.displayTitle)
                .font(.caption2.monospaced().weight(.semibold))
                .foregroundStyle(.secondary)
            Button(action: onClose) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.string("common.close", "Schließen"))
        }
        .padding(.horizontal, 14)
        .frame(height: 54)
    }

    @ViewBuilder
    private var content: some View {
        if store.favoriteCommands.isEmpty, !store.isSearching {
            ContentUnavailableView(
                L10n.string("quickPanel.empty.title", "Noch keine Favoriten"),
                systemImage: "star",
                description: Text(L10n.string(
                    "quickPanel.empty.detail",
                    "Commands lassen sich in der Befehlspalette mit dem Stern anheften."
                ))
            )
            .padding(18)
        } else {
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(Array(store.favoriteCommands.prefix(9).enumerated()), id: \.element.id) { index, command in
                        commandButton(command, number: index + 1)
                    }
                }
                .padding(8)
            }
        }
    }

    private func commandButton(_ command: DisplayPilotCommand, number: Int) -> some View {
        Button {
            execute(command)
        } label: {
            HStack(alignment: .center, spacing: 10) {
                Text("\(number)")
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 6))
                Image(systemName: command.systemImage)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(command.title)
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(command.availability.message ?? command.subtitle ?? command.group.title)
                        .font(.caption2)
                        .foregroundStyle(command.availability.message == nil
                            ? AnyShapeStyle(.secondary)
                            : AnyShapeStyle(.orange))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                if command.confirmationMessage != nil {
                    Image(systemName: "checkmark.shield")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(.thinMaterial.opacity(0.45), in: RoundedRectangle(cornerRadius: 9))
        .keyboardShortcut(KeyEquivalent(Character(String(number))), modifiers: [])
        .accessibilityLabel("\(number), \(command.title)")
        .accessibilityHint(command.availability.message ?? command.subtitle ?? command.group.title)
        .accessibilityIdentifier("quick-panel-command-\(command.id)")
    }

    @ViewBuilder
    private var confirmation: some View {
        if let command = store.pendingConfirmation {
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Label(command.confirmationMessage ?? "", systemImage: "checkmark.shield.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button(L10n.string("common.cancel", "Abbrechen")) { store.cancelConfirmation() }
                    Button(L10n.string("commandPalette.confirm", "Anwenden")) {
                        if store.confirmPendingCommand() { onClose() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(12)
        }
    }

    private func execute(_ command: DisplayPilotCommand) {
        if store.execute(command) { onClose() }
    }
}
