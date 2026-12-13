import Carbon.HIToolbox
import SwiftUI

struct WindowSwitcherShortcutSettingsCard: View {
    @Binding var settings: WindowSwitcherSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(
                L10n.string("windowSwitcher.enabled", "Fensterwechsler aktivieren"),
                isOn: $settings.isEnabled
            )
            .toggleStyle(.switch)

            shortcutList

            Toggle(
                L10n.string("windowSwitcher.replacesAltTab", "Vorhandenen Fensterwechsler nach erfolgreicher Registrierung beenden"),
                isOn: $settings.terminatesAltTabAfterRegistration
            )
            .toggleStyle(.switch)
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var shortcutList: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.string("windowSwitcher.shortcuts", "Shortcuts"))
                        .font(.subheadline.weight(.semibold))
                    Text(L10n.string("windowSwitcher.primaryShortcut.detail", "Standard ist Option + Tab."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    addShortcut()
                } label: {
                    Label(L10n.string("windowSwitcher.shortcut.add", "Shortcut hinzufügen"), systemImage: "plus")
                }
                .disabled(settings.shortcuts.count >= WindowSwitcherSettings.maximumShortcutCount)
                .controlSize(.small)
            }

            ForEach(settings.shortcuts) { shortcut in
                shortcutRow(shortcut)
            }
        }
    }

    private func shortcutRow(_ shortcut: WindowSwitcherShortcut) -> some View {
        HStack(spacing: 8) {
            Toggle("", isOn: shortcutEnabledBinding(id: shortcut.id))
                .labelsHidden()

            TextField(
                L10n.string("windowSwitcher.shortcut.name", "Name"),
                text: shortcutNameBinding(id: shortcut.id)
            )
            .textFieldStyle(.roundedBorder)
            .frame(minWidth: 120)

            HotKeyRecorder(shortcut: shortcutHotKeyBinding(id: shortcut.id))
                .frame(width: 132, height: 30)

            Picker("", selection: shortcutScopeBinding(id: shortcut.id)) {
                ForEach(WindowSwitcherShortcutScope.allCases) { scope in
                    Text(scope.title).tag(scope)
                }
            }
            .labelsHidden()
            .frame(width: 170)

            if shortcut.id != WindowSwitcherShortcut.primary.id {
                Button(role: .destructive) {
                    removeShortcut(id: shortcut.id)
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help(L10n.string("windowSwitcher.shortcut.remove", "Shortcut entfernen"))
            }
        }
        .padding(8)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func shortcutHotKeyBinding(id: String) -> Binding<AppHotKey> {
        Binding(
            get: { shortcut(withID: id)?.shortcut ?? .defaultWindowSwitcher },
            set: { newShortcut in
                updateShortcut(id: id) { $0.shortcut = newShortcut }
            }
        )
    }

    private func shortcutNameBinding(id: String) -> Binding<String> {
        Binding(
            get: { shortcut(withID: id)?.name ?? "" },
            set: { name in
                updateShortcut(id: id) { $0.name = name }
            }
        )
    }

    private func shortcutEnabledBinding(id: String) -> Binding<Bool> {
        Binding(
            get: { shortcut(withID: id)?.isEnabled ?? false },
            set: { isEnabled in
                updateShortcut(id: id) { $0.isEnabled = isEnabled }
            }
        )
    }

    private func shortcutScopeBinding(id: String) -> Binding<WindowSwitcherShortcutScope> {
        Binding(
            get: { shortcut(withID: id)?.scope ?? .allWindows },
            set: { scope in
                updateShortcut(id: id) { $0.scope = scope }
            }
        )
    }

    private func shortcut(withID id: String) -> WindowSwitcherShortcut? {
        settings.shortcuts.first { $0.id == id }
    }

    private func updateShortcut(id: String, update: (inout WindowSwitcherShortcut) -> Void) {
        guard let index = settings.shortcuts.firstIndex(where: { $0.id == id }) else {
            return
        }
        update(&settings.shortcuts[index])
    }

    private func addShortcut() {
        guard settings.shortcuts.count < WindowSwitcherSettings.maximumShortcutCount else {
            return
        }

        settings.shortcuts = WindowSwitcherShortcutSuggestions.appendedShortcut(to: settings.shortcuts)
    }

    private func removeShortcut(id: String) {
        guard id != WindowSwitcherShortcut.primary.id else {
            return
        }

        settings.shortcuts.removeAll { $0.id == id }
    }
}
