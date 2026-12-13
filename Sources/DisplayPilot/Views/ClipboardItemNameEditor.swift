import SwiftUI

struct ClipboardItemNameEditRequest: Identifiable {
    let id = UUID()
    let itemID: String
    let customName: String?
    let automaticName: String
}

struct ClipboardItemNameEditor: View {
    let request: ClipboardItemNameEditRequest
    let save: @MainActor (String?) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft: String
    @State private var isSaving = false
    @State private var error: String?
    @State private var saveTask: Task<Void, Never>?
    @FocusState private var isFocused: Bool

    init(request: ClipboardItemNameEditRequest, save: @escaping @MainActor (String?) async throws -> Void) {
        self.request = request
        self.save = save
        _draft = State(initialValue: request.customName ?? request.automaticName)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.string("clipboard.itemName.heading", "Eintrag umbenennen"))
                .font(.title3)
            TextField(L10n.string("clipboard.itemName.field", "Name"), text: $draft)
                .textFieldStyle(.roundedBorder)
                .focused($isFocused)
                .accessibilityIdentifier("clipboard-item-name-field")
                .onSubmit { commit(draft) }
            HStack {
                Text(L10n.string("clipboard.itemName.detail", "Der Inhalt bleibt unverändert."))
                Spacer()
                Text("\(draft.count)/\(ClipboardItemName.maximumLength)")
                    .foregroundStyle(draft.count > ClipboardItemName.maximumLength ? Color.red : Color.secondary)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            Button(L10n.string("clipboard.itemName.reset", "Automatischen Namen verwenden")) { commit(nil) }
                .buttonStyle(.link)
                .disabled(isSaving)
            HStack {
                if isSaving { ProgressView().controlSize(.small) }
                Spacer()
                Button(L10n.string("common.cancel", "Abbrechen")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(L10n.string("common.save", "Speichern")) { commit(draft) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(isSaving || !isValid)
                    .accessibilityIdentifier("clipboard-item-name-save")
            }
        }
        .padding(22)
        .frame(width: 400)
        .onAppear { isFocused = true }
        .onDisappear { saveTask?.cancel(); draft = ""; error = nil }
    }

    private func commit(_ value: String?) {
        guard !isSaving else { return }
        do { _ = try ClipboardItemName.normalized(value) }
        catch { self.error = error.localizedDescription; return }
        isSaving = true
        error = nil
        saveTask = Task { @MainActor in
            defer { isSaving = false }
            do {
                try await save(value)
                guard !Task.isCancelled else { return }
                dismiss()
            } catch {
                guard !Task.isCancelled else { return }
                self.error = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            }
        }
    }

    private var isValid: Bool {
        do { _ = try ClipboardItemName.normalized(draft); return true }
        catch { return false }
    }
}
