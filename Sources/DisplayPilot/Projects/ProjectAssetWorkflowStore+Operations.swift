import Foundation

struct ProjectAssetWorkflowInput: Equatable {
    var sourceURLs: [URL]
    var destinationURL: URL
    var names: [String]
    var recipe: ProjectAssetRecipe

    init(requests: [ProjectAssetRequest]) {
        sourceURLs = requests.map { $0.sourceURL.standardizedFileURL }
        destinationURL = requests.first?.destinationDirectory.standardizedFileURL ?? URL(fileURLWithPath: "/")
        names = requests.map(\.requestedName)
        recipe = requests.first?.recipe ?? .originalCopy
    }
}

extension ProjectAssetWorkflowStore {
    var hasUniquePreviewTargets: Bool {
        Set(previews.map { $0.targetURL.standardizedFileURL.path }).count == previews.count
    }

    func previewAssets() async {
        guard let (requests, input) = requestInput() else { return }
        do {
            var results = [ProjectAssetPreview]()
            for request in requests {
                try Task.checkCancellation()
                results.append(try await service.preview(request))
            }
            guard !Task.isCancelled, hasAssetAccess, matchesCurrent(input) else { return }
            previews = results
            previewInput = input
            if !hasUniquePreviewTargets {
                error = L10n.string("project.asset.workflow.error.duplicateName", "Jede Ausgabedatei braucht einen eigenen Namen.")
            } else {
                error = nil
            }
        } catch {
            previews = []
            previewInput = nil
            self.error = text(for: Task.isCancelled ? ProjectAssetError.cancelled : error)
        }
    }

    func createAssets() async {
        guard let (requests, input) = requestInput(), previewInput == input, hasValidPreview else {
            error = L10n.string("project.asset.workflow.error.previewRequired", "Aktualisiere die Vorschau vor dem Ablegen.")
            return
        }
        var created = [ProjectAssetReceipt]()
        do {
            for request in requests {
                try Task.checkCancellation()
                guard hasAssetAccess else { throw ProjectAssetError.cancelled }
                created.append(try await service.create(request))
                try Task.checkCancellation()
                guard hasAssetAccess else { throw ProjectAssetError.cancelled }
            }
            receipts = created
            previews = []
            previewInput = nil
            message = created.count == 1
                ? L10n.string("project.asset.workflow.created.single", "Datei abgelegt.")
                : L10n.format("project.asset.workflow.created", "%d Dateien abgelegt.", created.count)
            error = nil
        } catch {
            let retained = await rollback(created)
            receipts = retained
            previews = []
            previewInput = nil
            if retained.isEmpty {
                self.error = text(for: Task.isCancelled ? ProjectAssetError.cancelled : error)
            } else {
                self.error = L10n.format(
                    "project.asset.workflow.error.partial",
                    "%d Dateien bleiben erhalten und können einzeln rückgängig gemacht werden.",
                    retained.count
                )
            }
        }
    }

    func undoAssets() async {
        let current = receipts
        guard !current.isEmpty else { return }
        var retained = [ProjectAssetReceipt]()
        for receipt in current.reversed() {
            do {
                try Task.checkCancellation()
                try await service.undo(receipt)
            } catch {
                retained.append(receipt)
                self.error = text(for: Task.isCancelled ? ProjectAssetError.cancelled : error)
                retained.append(contentsOf: current.prefix { $0.id != receipt.id })
                break
            }
        }
        receipts = retained.reversed()
        if receipts.isEmpty {
            message = L10n.string("project.asset.workflow.undone", "Eigene Ablagen wurden entfernt.")
            error = nil
        }
    }

    private func rollback(_ receipts: [ProjectAssetReceipt]) async -> [ProjectAssetReceipt] {
        let service = service
        return await Task.detached {
            var retained = [ProjectAssetReceipt]()
            for receipt in receipts.reversed() {
                do { try await service.undo(receipt) }
                catch { retained.append(receipt) }
            }
            return retained.reversed()
        }.value
    }

    func begin(_ work: @escaping @MainActor () async -> Void) {
        guard requireAccess(), operation == nil else { return }
        isWorking = true
        let id = UUID()
        operationID = id
        operation = Task { @MainActor [weak self] in
            defer { self?.finishOperation(id) }
            await work()
        }
    }

    private func finishOperation(_ id: UUID) {
        guard operationID == id else { return }
        isWorking = false
        operation = nil
        operationID = nil
    }

    func text(for error: Error) -> String {
        if let error = error as? ProjectAssetError {
            switch error {
            case .cancelled:
                return L10n.string("project.asset.workflow.cancelled", "Dateiablage abgebrochen.")
            case .sourceUnavailable, .sourceIsSymlink:
                return L10n.string("project.asset.workflow.error.source", "Eine Quelldatei ist nicht verfügbar.")
            case .destinationUnavailable, .destinationIsSymlink:
                return L10n.string("project.asset.workflow.error.destination", "Der Zielordner ist nicht verfügbar.")
            case .invalidName:
                return L10n.string("project.asset.workflow.error.name", "Ein Ausgabename ist ungültig.")
            case .nameConflict:
                return L10n.string("project.asset.workflow.error.conflict", "Eine Ausgabedatei existiert bereits.")
            case .inputTooLarge:
                return L10n.string("project.asset.workflow.error.size", "Die Datei überschreitet die erlaubte Größe.")
            case .imageRequired, .unsupportedImage:
                return L10n.string("project.asset.workflow.error.image", "Für dieses Rezept wird ein unterstütztes Bild benötigt.")
            case .imageTooLarge:
                return L10n.string("project.asset.workflow.error.imageSize", "Das Bild überschreitet die erlaubte Pixelzahl.")
            case .jpegCannotRepresentTransparency:
                return L10n.string("project.asset.workflow.error.jpegAlpha", "JPEG unterstützt dieses transparente Bild nicht.")
            case .encodingFailed:
                return L10n.string("project.asset.workflow.error.encoding", "Das Bild konnte nicht erstellt werden.")
            case .undoUnavailable:
                return L10n.string("project.asset.workflow.error.undoUnavailable", "Diese Ablage kann nicht rückgängig gemacht werden.")
            case .undoRefusedBecauseChanged:
                return L10n.string("project.asset.workflow.error.undoChanged", "Eine Datei wurde geändert und bleibt erhalten.")
            }
        }
        return L10n.string("project.asset.workflow.error", "Die Dateiablage konnte nicht abgeschlossen werden.")
    }
}
