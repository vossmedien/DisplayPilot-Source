import SwiftUI

struct ClipboardSnippetEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var snippet: ClipboardSnippet
    let collections: [ClipboardCollection]
    let save: (ClipboardSnippet) -> Void

    init(
        snippet: ClipboardSnippet,
        collections: [ClipboardCollection],
        save: @escaping (ClipboardSnippet) -> Void
    ) {
        _snippet = State(initialValue: snippet)
        self.collections = collections
        self.save = save
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.string("clipboard.snippet.editor.title", "Snippet"))
                .font(.title3.weight(.semibold))
            LabeledContent(L10n.string("common.name", "Name")) {
                TextField(L10n.string("clipboard.snippet.editor.name", "Zum Beispiel E-Mail-Signatur"), text: $snippet.name)
                    .frame(width: 300)
            }
            LabeledContent(L10n.string("clipboard.snippet.editor.keyword", "Kürzel")) {
                TextField(";signature", text: optionalBinding($snippet.keyword))
                    .frame(width: 180)
            }
            Toggle(
                L10n.string("clipboard.snippet.editor.expansion", "Kürzel beim Tippen automatisch ersetzen"),
                isOn: $snippet.isExpansionEnabled
            )
            .toggleStyle(.switch)
            if snippet.isExpansionEnabled {
                Text(L10n.string(
                    "clipboard.snippet.editor.expansionDetail",
                    "Das Kürzel benötigt 2 bis 80 Zeichen ohne Leerzeichen. {{ask:…}} ist bei automatischer Ersetzung nicht verfügbar."
                ))
                .font(.caption)
                .foregroundStyle(expansionConfigurationIsValid ? Color.secondary : Color.red)
            }
            Text(L10n.string("clipboard.snippet.editor.content", "Inhalt"))
                .font(.headline)
            TextEditor(text: $snippet.template)
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(6)
                .frame(minHeight: 190)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 6))
                .overlay { RoundedRectangle(cornerRadius: 6).stroke(.separator, lineWidth: 1) }
            collectionPicker
            HStack {
                Spacer()
                Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) { dismiss() }
                Button(L10n.string("common.save", "Speichern")) {
                    save(snippet)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canSave)
            }
        }
        .padding(20)
        .frame(width: 540)
    }

    @ViewBuilder
    private var collectionPicker: some View {
        if !collections.isEmpty {
            Text(L10n.string("clipboard.snippet.editor.collections", "Sammlungen"))
                .font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 2), alignment: .leading, spacing: 7) {
                ForEach(collections) { collection in
                    Toggle(collection.name, isOn: collectionBinding(collection.id))
                        .toggleStyle(.checkbox)
                        .lineLimit(1)
                }
            }
        }
    }

    private var canSave: Bool {
        !snippet.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !snippet.template.isEmpty
            && expansionConfigurationIsValid
    }

    private var expansionConfigurationIsValid: Bool {
        guard snippet.isExpansionEnabled else { return true }
        guard let keyword = snippet.keyword?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return (2...80).contains(keyword.count)
            && keyword.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil
            && !snippet.template.contains("{{ask:")
            && snippet.template.utf8.count <= 64 * 1_024
    }

    private func optionalBinding(_ value: Binding<String?>) -> Binding<String> {
        Binding(get: { value.wrappedValue ?? "" }, set: { value.wrappedValue = $0.isEmpty ? nil : $0 })
    }

    private func collectionBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { snippet.collectionIDs.contains(id) },
            set: { enabled in
                if enabled { snippet.collectionIDs.insert(id) } else { snippet.collectionIDs.remove(id) }
            }
        )
    }
}

struct ClipboardSnippetPromptEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var request: ClipboardSnippetPromptRequest
    let submitTitle: String?
    let cancel: () -> Void
    let submit: (ClipboardSnippetPromptRequest) -> Void

    init(
        request: ClipboardSnippetPromptRequest,
        submitTitle: String? = nil,
        cancel: @escaping () -> Void,
        submit: @escaping (ClipboardSnippetPromptRequest) -> Void
    ) {
        _request = State(initialValue: request)
        self.submitTitle = submitTitle
        self.cancel = cancel
        self.submit = submit
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(request.snippetName).font(.title3.weight(.semibold))
            Text(L10n.string("clipboard.snippet.prompt.detail", "Ergänze die Werte für dieses Snippet."))
                .foregroundStyle(.secondary)
            ForEach(request.promptNames, id: \.self) { name in
                LabeledContent(name) {
                    TextField(name, text: answerBinding(name)).frame(width: 280)
                }
            }
            HStack {
                Spacer()
                Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) {
                    cancel()
                    dismiss()
                }
                Button(submitTitle ?? L10n.string("clipboard.snippet.prompt.copy", "Rendern und kopieren")) {
                    submit(request)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private func answerBinding(_ name: String) -> Binding<String> {
        Binding(get: { request.answers[name] ?? "" }, set: { request.answers[name] = $0 })
    }
}
