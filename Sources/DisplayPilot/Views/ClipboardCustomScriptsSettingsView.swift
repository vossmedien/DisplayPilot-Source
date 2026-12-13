import SwiftUI

struct ClipboardCustomScriptsSettingsView: View {
    @ObservedObject var settingsStore: DisplayPilotSettingsStore
    @State private var editingScript: ClipboardCustomScript?
    @State private var scriptToDelete: ClipboardCustomScript?
    @State private var showsActivationConfirmation = false

    private var settings: ClipboardSettings { settingsStore.settings.clipboard }

    var body: some View {
        ClipboardSettingsPanel(
            title: L10n.string("clipboard.script.settings.title", "Eigene Skripte"),
            systemImage: "chevron.left.forwardslash.chevron.right"
        ) {
            Toggle(
                L10n.string(
                    "clipboard.script.settings.enabled",
                    "Manuelle Shell- und JavaScript-Aktionen aktivieren"
                ),
                isOn: activationBinding
            )
            .toggleStyle(.switch)

            Text(L10n.string(
                "clipboard.script.settings.detail",
                "Aktive Skripte erscheinen im Kontextmenü von Texteinträgen. Sie laufen nur nach einem bewussten Klick, erhalten den Text über die Standardeingabe und geben den neuen Text über die Standardausgabe zurück."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)

            HStack {
                Text(L10n.plural(
                    "clipboard.script.settings.count",
                    count: settings.customScripts.count,
                    zero: "Keine eigenen Skripte",
                    one: "Ein eigenes Skript",
                    other: "%d eigene Skripte"
                ))
                .font(.caption.weight(.semibold))
                Spacer()
                Menu {
                    ForEach(ClipboardCustomScriptLanguage.allCases) { language in
                        Button {
                            editingScript = .template(for: language)
                        } label: {
                            Label(language.localizedTitle, systemImage: language.systemImage)
                        }
                    }
                } label: {
                    Label(L10n.string("clipboard.script.settings.add", "Skript hinzufügen"), systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
            }

            if settings.customScripts.isEmpty {
                Text(L10n.string(
                    "clipboard.script.settings.empty",
                    "JavaScript läuft in einem separaten lokalen Hilfsprozess ohne Datei- oder Netzwerk-API. Shell-Skripte besitzen dagegen deine normalen Benutzerrechte und sollten nur aus vertrauenswürdiger Quelle stammen."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 6) {
                    ForEach(settings.customScripts) { script in
                        scriptRow(script)
                    }
                }
            }
        }
        .confirmationDialog(
            L10n.string("clipboard.script.enable.title", "Eigene Skripte aktivieren?"),
            isPresented: $showsActivationConfirmation,
            titleVisibility: .visible
        ) {
            Button(L10n.string("clipboard.script.enable.confirm", "Manuelle Skripte aktivieren")) {
                settingsStore.updateClipboardSettings { $0.isCustomScriptExecutionEnabled = true }
            }
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) {}
        } message: {
            Text(L10n.string(
                "clipboard.script.enable.warning",
                "JavaScript wird lokal isoliert und bei Zeitüberschreitung beendet. Shell-Skripte können mit deinen Benutzerrechten auf Dateien und Netzwerk zugreifen. Skripte starten niemals automatisch."
            ))
        }
        .confirmationDialog(
            L10n.string("clipboard.script.delete.title", "Skript löschen?"),
            isPresented: Binding(
                get: { scriptToDelete != nil },
                set: { if !$0 { scriptToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(L10n.string("common.delete", "Löschen"), role: .destructive) {
                guard let id = scriptToDelete?.id else { return }
                settingsStore.updateClipboardSettings { settings in
                    settings.customScripts.removeAll { $0.id == id }
                }
                scriptToDelete = nil
            }
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) {}
        }
        .sheet(item: $editingScript) { script in
            ClipboardCustomScriptEditor(script: script) { updated in
                save(updated)
                editingScript = nil
            } onCancel: {
                editingScript = nil
            }
        }
    }

    private func scriptRow(_ script: ClipboardCustomScript) -> some View {
        HStack(spacing: 9) {
            Image(systemName: script.language.systemImage)
                .frame(width: 24, height: 24)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(script.name)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                Text("\(script.language.localizedTitle) · \(Int(script.timeoutSeconds)) s")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: enabledBinding(for: script.id))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            Button {
                editingScript = script
            } label: {
                Image(systemName: "pencil")
            }
            .buttonStyle(.plain)
            .help(L10n.string("common.edit", "Bearbeiten"))
            Button(role: .destructive) {
                scriptToDelete = script
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.plain)
            .help(L10n.string("common.delete", "Löschen"))
        }
        .padding(8)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private var activationBinding: Binding<Bool> {
        Binding(
            get: { settings.isCustomScriptExecutionEnabled },
            set: { enabled in
                if enabled {
                    showsActivationConfirmation = true
                } else {
                    settingsStore.updateClipboardSettings { $0.isCustomScriptExecutionEnabled = false }
                }
            }
        )
    }

    private func enabledBinding(for id: String) -> Binding<Bool> {
        Binding(
            get: { settings.customScripts.first(where: { $0.id == id })?.isEnabled == true },
            set: { enabled in
                settingsStore.updateClipboardSettings { settings in
                    guard let index = settings.customScripts.firstIndex(where: { $0.id == id }) else { return }
                    settings.customScripts[index].isEnabled = enabled
                }
            }
        )
    }

    private func save(_ script: ClipboardCustomScript) {
        guard let normalized = script.normalized() else { return }
        settingsStore.updateClipboardSettings { settings in
            if let index = settings.customScripts.firstIndex(where: { $0.id == normalized.id }) {
                settings.customScripts[index] = normalized
            } else if settings.customScripts.count < ClipboardCustomScript.maximumCount {
                settings.customScripts.append(normalized)
            }
        }
    }
}

private struct ClipboardCustomScriptEditor: View {
    @State private var draft: ClipboardCustomScript
    let onSave: (ClipboardCustomScript) -> Void
    let onCancel: () -> Void

    init(
        script: ClipboardCustomScript,
        onSave: @escaping (ClipboardCustomScript) -> Void,
        onCancel: @escaping () -> Void
    ) {
        _draft = State(initialValue: script)
        self.onSave = onSave
        self.onCancel = onCancel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.string("clipboard.script.editor.title", "Eigenes Skript"))
                .font(.title3.weight(.semibold))

            LabeledContent(L10n.string("clipboard.script.editor.name", "Name")) {
                TextField("", text: $draft.name)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 320)
            }
            Picker(
                L10n.string("clipboard.script.editor.language", "Sprache"),
                selection: $draft.language
            ) {
                ForEach(ClipboardCustomScriptLanguage.allCases) { language in
                    Text(language.localizedTitle).tag(language)
                }
            }
            .pickerStyle(.segmented)

            Text(draft.language == .javaScript
                ? L10n.string(
                    "clipboard.script.editor.javascriptHint",
                    "Der Eingabetext steht als „input“ bereit. Gib mit return einen String zurück."
                )
                : L10n.string(
                    "clipboard.script.editor.shellHint",
                    "Der Eingabetext kommt über stdin. Schreibe das Ergebnis nach stdout."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)

            TextEditor(text: $draft.source)
                .font(.system(.body, design: .monospaced))
                .frame(minWidth: 520, minHeight: 220)
                .padding(6)
                .background(.background, in: RoundedRectangle(cornerRadius: 7))
                .overlay {
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
                }

            Stepper(
                L10n.format("clipboard.script.editor.timeout", "Timeout: %.0f Sekunden", draft.timeoutSeconds),
                value: $draft.timeoutSeconds,
                in: 1...30,
                step: 1
            )
            Toggle(L10n.string("clipboard.script.editor.active", "Im Kontextmenü anzeigen"), isOn: $draft.isEnabled)

            HStack {
                Spacer()
                Button(L10n.string("common.cancel", "Abbrechen"), action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(L10n.string("common.save", "Speichern")) { onSave(draft) }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(draft.normalized() == nil)
            }
        }
        .padding(20)
    }
}
