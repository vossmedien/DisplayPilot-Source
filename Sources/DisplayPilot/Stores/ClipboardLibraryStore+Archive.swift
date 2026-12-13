import Foundation

@MainActor
extension ClipboardLibraryStore {
    func exportLibrary(to url: URL) async {
        isPerformingAction = true
        errorMessage = nil
        do {
            let archive = ClipboardLibraryArchive(
                collections: collections,
                smartCollections: smartCollections,
                snippets: snippets
            )
            try await archiveService.exportArchive(archive, to: url)
            showNotice(.exported)
        } catch {
            present(error)
        }
        isPerformingAction = false
    }

    func importLibrary(from url: URL) async {
        isPerformingAction = true
        errorMessage = nil
        do {
            let archive = try await archiveService.importArchive(from: url)
            guard archive.version == ClipboardLibraryArchive.currentVersion else {
                throw ClipboardLibraryError.unsupportedArchive(archive.version)
            }
            let repository = try repositoryProvider.repository()
            try await repository.prepare()
            var collectionNames = try await repository.collections().map { ($0.id, $0.name) }
            var collectionIDMap: [String: String] = [:]
            for imported in archive.collections {
                var value = imported
                value.name = uniqueImportedName(value.name, id: value.id, existing: collectionNames)
                try await repository.saveCollection(value)
                collectionIDMap[imported.id] = value.id
                replaceNameEntry(id: value.id, name: value.name, values: &collectionNames)
            }

            var smartNames = try await repository.smartCollections().map { ($0.id, $0.name) }
            for imported in archive.smartCollections {
                var value = imported
                value.name = uniqueImportedName(value.name, id: value.id, existing: smartNames)
                try await repository.saveSmartCollection(value)
                replaceNameEntry(id: value.id, name: value.name, values: &smartNames)
            }

            var snippetNames = try await repository.snippets().map { ($0.id, $0.name) }
            for imported in archive.snippets {
                var value = imported
                value.name = uniqueImportedName(value.name, id: value.id, existing: snippetNames)
                value.collectionIDs = Set(value.collectionIDs.compactMap { collectionIDMap[$0] })
                try await repository.saveSnippet(value)
                replaceNameEntry(id: value.id, name: value.name, values: &snippetNames)
            }
            let result = ClipboardLibraryImportResult(
                collectionCount: archive.collections.count,
                smartCollectionCount: archive.smartCollections.count,
                snippetCount: archive.snippets.count
            )
            showNotice(.imported(result))
            if !archive.snippets.isEmpty {
                NotificationCenter.default.post(name: .displayPilotClipboardSnippetsDidChange, object: nil)
            }
            NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
            reload()
        } catch {
            present(error)
        }
        isPerformingAction = false
    }

    private func uniqueImportedName(
        _ proposed: String,
        id: String,
        existing: [(String, String)]
    ) -> String {
        let trimmed = proposed.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty
            ? L10n.string("clipboard.library.import.unnamed", "Importierter Eintrag")
            : String(trimmed.prefix(70))
        let ownName = existing.first { $0.0 == id }?.1
        if ownName.map({ normalizedName($0) == normalizedName(base) }) == true { return base }
        let used = Set(existing.filter { $0.0 != id }.map { normalizedName($0.1) })
        if !used.contains(normalizedName(base)) { return base }
        for index in 1...999 {
            let suffix = index == 1
                ? L10n.string("clipboard.library.import.suffix", "Import")
                : L10n.format("clipboard.library.import.numberedSuffix", "Import %d", index)
            let candidate = String("\(base) (\(suffix))".prefix(80))
            if !used.contains(normalizedName(candidate)) { return candidate }
        }
        return String("\(base) \(UUID().uuidString.prefix(6))".prefix(80))
    }

    private func normalizedName(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }

    private func replaceNameEntry(id: String, name: String, values: inout [(String, String)]) {
        values.removeAll { $0.0 == id }
        values.append((id, name))
    }
}
