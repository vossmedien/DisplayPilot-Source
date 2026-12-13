import SwiftUI
import Translation

struct ImageTextReviewView: View {
    let original: String
    let onCopy: (String) -> Void
    let onBack: () -> Void
    let onClose: () -> Void
    @State private var targetLanguage = Locale.current.language.languageCode?.identifier ?? "en"
    @State private var languages: [String] = []
    @State private var translated = ""
    @State private var configuration: TranslationSession.Configuration?
    @State private var isTranslating = false
    @State private var error: String?
    @State private var generation = UUID()
    @State private var preparation: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button(action: onBack) { Image(systemName: "chevron.left") }
                    .accessibilityLabel(L10n.string("common.back", "Zurück"))
                Text(L10n.string("image.text.title", "Text im Bild")).font(.body.weight(.medium))
                Spacer()
                Button(action: onClose) { Image(systemName: "xmark") }
                    .keyboardShortcut(.cancelAction).accessibilityLabel(L10n.string("common.close", "Schließen"))
            }
            HStack(alignment: .top, spacing: 14) {
                textColumn(original, title: L10n.string("image.text.original", "Erkannter Text"), id: "image-text-original")
                if !translated.isEmpty {
                    textColumn(translated, title: L10n.string("image.text.translation", "Übersetzung"), id: "image-text-translation")
                }
            }
            if let error { StatusMessageView(message: error, style: .error) }
            HStack(spacing: 12) {
                Picker(L10n.string("image.text.target", "Übersetzen nach"), selection: $targetLanguage) {
                    ForEach(languages.isEmpty ? [targetLanguage] : languages, id: \.self) { language in
                        Text(Locale.current.localizedString(forLanguageCode: language) ?? language).tag(language)
                    }
                }
                .frame(maxWidth: 280).disabled(isTranslating)
                .accessibilityIdentifier("image-text-target-language")
                if isTranslating {
                    ProgressView().controlSize(.small)
                    Button(L10n.string("common.cancel", "Abbrechen")) { cancelTranslation() }
                } else {
                    Button(L10n.string("image.text.translate", "Lokal übersetzen")) { beginTranslation() }
                        .accessibilityIdentifier("image-text-translate")
                }
                Spacer()
            }
            Text(L10n.string("image.text.localDetail", "OCR und Übersetzung laufen lokal auf deinem Mac. Falls Sprachdaten fehlen, fragt macOS vor dem Download nach."))
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(18).background(.regularMaterial).clipShape(RoundedRectangle(cornerRadius: 16))
        .task {
            let supported = await Self.supportedLanguageCodes()
            guard !Task.isCancelled else { return }
            languages = Array(Set(supported)).sorted {
                (Locale.current.localizedString(forLanguageCode: $0) ?? $0)
                    .localizedStandardCompare(Locale.current.localizedString(forLanguageCode: $1) ?? $1) == .orderedAscending
            }
            if !languages.contains(targetLanguage) { targetLanguage = languages.first ?? "en" }
        }
        .onChange(of: targetLanguage) { _, _ in cancelTranslation(); translated = "" }
        .onDisappear { cancelTranslation() }
        .translationTask(configuration, action: Self.translationAction(text: original) { [id = generation] result in
            guard !Task.isCancelled, generation == id else { return }
            switch result {
            case .success(let text): translated = text
            case .failure:
                error = L10n.string("image.text.translationFailed", "Die Übersetzung wurde nicht abgeschlossen. Prüfe die Sprachverfügbarkeit oder versuche es erneut.")
            }
            isTranslating = false
        })
    }

    private func textColumn(_ text: String, title: String, id: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(L10n.string("common.copy", "Kopieren")) { onCopy(text) }
                    .accessibilityIdentifier(id + "-copy")
            }
            ScrollView {
                Text(text).font(.body).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(8)
            }
                .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel(title).accessibilityIdentifier(id)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private nonisolated static func supportedLanguageCodes() async -> [String] {
        let availability = LanguageAvailability()
        let languages = await availability.supportedLanguages
        return languages.compactMap { $0.languageCode?.identifier }
    }

    // TranslationSession is not Sendable. Keep it within the system callback's
    // nonisolated task and send only the resulting text back to the UI actor.
    private nonisolated static func translationAction(
        text: String, completion: @escaping @MainActor @Sendable (Result<String, Error>) -> Void
    ) -> (TranslationSession) async -> Void {
        { session in
            do { await completion(.success(try await session.translate(text).targetText)) }
            catch { await completion(.failure(error)) }
        }
    }

    private func beginTranslation() {
        guard !isTranslating else { return }
        guard original.count <= 20_000 else {
            error = L10n.string("image.text.translationTooLong", "Übersetze bis zu 20.000 Zeichen auf einmal. Du kannst den vollständigen erkannten Text weiterhin kopieren.")
            return
        }
        error = nil
        translated = ""
        isTranslating = true
        generation = UUID()
        let id = generation
        preparation = Task { @MainActor in
            do {
                let target = Locale.Language(identifier: targetLanguage)
                let status = try await LanguageAvailability().status(for: original, to: target)
                guard !Task.isCancelled, generation == id else { return }
                guard status != .unsupported else {
                    error = L10n.string("image.text.unsupportedLanguage", "Dieses Sprachpaar wird auf diesem Mac nicht unterstützt. Wähle eine andere Zielsprache.")
                    isTranslating = false
                    return
                }
                if configuration?.target == target { configuration?.invalidate() }
                else { configuration = .init(target: target) }
            } catch {
                guard !Task.isCancelled, generation == id else { return }
                self.error = L10n.string("image.text.languageUnknown", "Die Ausgangssprache konnte nicht sicher erkannt werden.")
                isTranslating = false
            }
        }
    }

    private func cancelTranslation() {
        generation = UUID()
        preparation?.cancel()
        preparation = nil
        configuration = nil
        isTranslating = false
    }
}
