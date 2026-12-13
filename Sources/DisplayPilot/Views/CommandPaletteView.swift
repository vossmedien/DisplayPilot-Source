import SwiftUI

struct CommandPaletteView: View {
    @ObservedObject var store: CommandPaletteStore
    let shortcut: AppHotKey
    let onClose: () -> Void
    let onCancel: () -> Void

    @FocusState private var searchIsFocused: Bool
    @State private var selectedID: String?

    var body: some View {
        VStack(spacing: 0) {
            searchHeader
            Divider()
            commandList
            confirmationBar
            Divider()
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(.white.opacity(0.2), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.28), radius: 28, y: 14)
        .onAppear {
            selectFirstResult()
            searchIsFocused = true
        }
        .onChange(of: store.query) { _, _ in selectFirstResult() }
        .onMoveCommand(perform: moveSelection)
        .onExitCommand(perform: exit)
    }

    private var searchHeader: some View {
        HStack(spacing: 12) {
            Image(systemName: "command")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.secondary)
            TextField(
                L10n.string("commandPalette.search.placeholder", "Aktion, Workspace, Fenster oder Automation suchen …"),
                text: $store.query
            )
            .textFieldStyle(.plain)
            .font(.title3)
            .focused($searchIsFocused)
            .onSubmit { submit() }
            .onKeyPress(.downArrow) {
                moveSelection(.down)
                return .handled
            }
            .onKeyPress(.upArrow) {
                moveSelection(.up)
                return .handled
            }
            .accessibilityLabel(L10n.string("commandPalette.search.label", "Befehle durchsuchen"))
            .accessibilityIdentifier("command-palette-search")

            Text(shortcut.displayTitle)
                .font(.caption.monospaced().weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(.thinMaterial, in: Capsule())
            if store.isSearching {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel(L10n.string("commandPalette.search.running", "Lokale Quellen werden durchsucht"))
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 62)
    }

    private var commandList: some View {
        ScrollView {
            LazyVStack(spacing: 3) {
                if store.visibleCommands.isEmpty {
                    ContentUnavailableView(
                        L10n.string("commandPalette.empty.title", "Kein Befehl gefunden"),
                        systemImage: "magnifyingglass",
                        description: Text(L10n.string("commandPalette.empty.detail", "Versuche einen anderen Suchbegriff."))
                    )
                    .frame(height: 320)
                } else {
                    ForEach(DisplayPilotCommandGroup.allCases, id: \.self) { group in
                        let commands = store.visibleCommands.filter { $0.group == group }
                        if !commands.isEmpty {
                            HStack {
                                Text(group.title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("\(commands.count)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.top, 7)
                            .accessibilityAddTraits(.isHeader)
                            ForEach(commands) { command in
                                commandRow(command)
                            }
                        }
                    }
                }
            }
            .padding(8)
        }
    }

    private func commandRow(_ command: DisplayPilotCommand) -> some View {
        HStack(spacing: 11) {
            Image(systemName: command.systemImage)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 28, height: 28)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 7))

            VStack(alignment: .leading, spacing: 2) {
                Text(command.title).font(.subheadline.weight(.medium)).lineLimit(2)
                Text(command.availability.message ?? command.subtitle ?? command.group.title)
                    .font(.caption2)
                    .foregroundStyle(command.availability.message == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            if command.confirmationMessage != nil {
                Image(systemName: "checkmark.shield")
                    .foregroundStyle(.secondary)
                    .help(L10n.string("commandPalette.requiresConfirmation", "Erfordert Bestätigung"))
            }
            if case .requiresPermission = command.availability {
                Image(systemName: "lock.trianglebadge.exclamationmark")
                    .foregroundStyle(.orange)
            }
            if command.supportsQuickPanelPinning {
                Button {
                    store.toggleFavorite(command.id)
                } label: {
                    Image(systemName: store.favoriteIDs.contains(command.id) ? "star.fill" : "star")
                        .foregroundStyle(store.favoriteIDs.contains(command.id) ? .yellow : .secondary)
                }
                .buttonStyle(.plain)
                .help(L10n.string("commandPalette.favorite", "Favorit umschalten"))
                .accessibilityLabel(L10n.format("commandPalette.favorite.accessibility", "Favorit für %@ umschalten", command.title))
            }
        }
        .padding(.horizontal, 11)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
        .background(selectedID == command.id ? Color.accentColor.opacity(0.22) : .clear, in: RoundedRectangle(cornerRadius: 9))
        .onTapGesture { selectedID = command.id; executeSelected() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selectedID == command.id ? [.isSelected] : [])
        .accessibilityIdentifier("command-palette-command-\(command.id)")
    }

    private var footer: some View {
        HStack(spacing: 14) {
            Label(L10n.string("commandPalette.footer.navigate", "Navigieren"), systemImage: "arrow.up.arrow.down")
            Label(L10n.string("commandPalette.footer.run", "Ausführen"), systemImage: "return")
            Button {
                store.resetRankingData()
            } label: {
                Label(
                    L10n.string("commandPalette.ranking.reset", "Ranking zurücksetzen"),
                    systemImage: "arrow.counterclockwise"
                )
            }
            .buttonStyle(.plain)
            Spacer()
            if let result = store.lastResult {
                Text(result.message)
                    .lineLimit(1)
                    .foregroundStyle(result.succeeded ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
            }
            Button(L10n.string("common.close", "Schließen"), action: onCancel).buttonStyle(.plain)
        }
        .font(.caption2).foregroundStyle(.secondary)
        .padding(.horizontal, 16).frame(height: 36)
    }

    @ViewBuilder
    private var confirmationBar: some View {
        if let command = store.pendingConfirmation {
            Divider()
            HStack(spacing: 10) {
                Image(systemName: "checkmark.shield.fill").foregroundStyle(.orange)
                Text(command.confirmationMessage ?? "")
                    .font(.caption.weight(.medium)).lineLimit(2)
                Spacer(minLength: 8)
                Button(L10n.string("common.cancel", "Abbrechen")) {
                    store.cancelConfirmation()
                }
                .keyboardShortcut(.cancelAction)
                Button(L10n.string("commandPalette.confirm", "Anwenden")) {
                    confirmPending()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(Color.orange.opacity(0.08))
            .accessibilityElement(children: .contain)
        }
    }

    private func selectFirstResult() { selectedID = store.visibleCommands.first?.id }

    private func moveSelection(_ direction: MoveCommandDirection) {
        let commands = store.visibleCommands
        guard !commands.isEmpty else { return }
        let index = commands.firstIndex(where: { $0.id == selectedID }) ?? 0
        selectedID = commands[direction == .down ? min(index + 1, commands.count - 1) : max(index - 1, 0)].id
    }

    private func executeSelected() {
        guard let command = store.visibleCommands.first(where: { $0.id == selectedID }) else { return }
        if store.execute(command) { onClose() }
    }

    private func submit() {
        store.pendingConfirmation == nil ? executeSelected() : confirmPending()
    }

    private func confirmPending() {
        if store.confirmPendingCommand() { onClose() }
    }

    private func exit() {
        if store.pendingConfirmation != nil {
            store.cancelConfirmation()
        } else {
            onCancel()
        }
    }
}
