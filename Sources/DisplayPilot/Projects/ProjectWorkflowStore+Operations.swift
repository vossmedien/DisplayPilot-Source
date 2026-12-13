import AppKit
import Foundation

struct ProjectWorkflowInput: Equatable {
    var templateID: String
    var projectName: String
    var values: [String: String]
    var destinationURL: URL

    init(_ request: ProjectTemplateRequest) {
        templateID = request.template.id
        projectName = request.values.projectName
        values = request.values.values
        destinationURL = request.destinationDirectory.standardizedFileURL
    }
}

extension ProjectWorkflowStore {
    func loadCatalog() async {
        guard requireAccess() else { return }
        do {
            let imported = try await catalogStore.load()
            guard !Task.isCancelled, hasProjectAccess else { return }
            templates = ProjectTemplateCatalog.starters + imported.filter { item in
                !ProjectTemplateCatalog.starters.contains(where: { $0.id == item.id })
            }
            if selectedTemplate == nil { selectTemplate(ProjectTemplateCatalog.websiteStarter.id) }
        } catch { self.error = text(for: error) }
    }

    func beginPreview() { begin { [weak self] in await self?.refreshPreview() } }
    func beginCreation() { begin { [weak self] in await self?.createProject() } }
    func beginUndo() { begin { [weak self] in await self?.undo() } }
    func beginStructureImport() { begin { [weak self] in await self?.importStructure() } }

    func cancelCurrentOperation() {
        activePicker?.cancel(nil)
        operation?.cancel()
    }

    private func refreshPreview() async {
        guard let (request, input) = request() else { return }
        do {
            let result = try await service.preview(request)
            guard !Task.isCancelled, hasProjectAccess, matchesCurrent(input) else { return }
            preview = result
            previewInput = input
            error = nil
        } catch {
            guard !Task.isCancelled else {
                self.error = text(for: ProjectTemplateError.cancelled)
                return
            }
            preview = nil
            self.error = text(for: error)
        }
    }

    private func createProject() async {
        guard let (request, input) = request(), previewInput == input,
              preview?.destinationState == .available else {
            error = L10n.string("project.workflow.error.previewRequired", "Aktualisiere die Vorschau vor dem Erstellen.")
            return
        }
        do {
            let result = try await service.create(request)
            receipt = result
            saveReceiptBookmark(for: result.createdRootURL)
            preview = nil
            previewInput = nil
            message = L10n.string("project.workflow.created", "Projekt erstellt.")
            error = nil
            guard !Task.isCancelled, hasProjectAccess, matchesCurrent(input),
                  let profile = workspaceProfiles.first(where: { $0.id == selectedWorkspaceProfileID }),
                  let sceneApplying else { return }
            try Task.checkCancellation()
            do { try await sceneApplying(profile) }
            catch {
                guard !Task.isCancelled else { return }
                self.error = text(for: error)
            }
        } catch {
            guard !Task.isCancelled else {
                self.error = text(for: ProjectTemplateError.cancelled)
                return
            }
            self.error = text(for: error)
        }
    }

    private func undo() async {
        guard let receipt else { return }
        do {
            try await service.undo(receipt)
            self.receipt = nil
            receiptBookmarkData = nil
            message = L10n.string("project.workflow.undone", "Projekt wieder entfernt.")
            error = nil
        } catch {
            self.error = text(for: Task.isCancelled ? ProjectTemplateError.cancelled : error)
        }
    }

    private func importStructure() async {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        activePicker = panel
        defer { activePicker = nil }
        guard panel.runModal() == .OK, !Task.isCancelled, hasProjectAccess, let url = panel.url else { return }
        do {
            let template = try await service.importStructure(from: url, title: url.lastPathComponent,
                summary: L10n.string("project.template.import.summary", "Importierte lokale Projektstruktur."))
            guard !Task.isCancelled, hasProjectAccess else { return }
            var updated = customTemplates
            updated.append(template)
            try await catalogStore.save(updated)
            guard !Task.isCancelled, hasProjectAccess else { return }
            templates.append(template)
            selectedTemplateID = template.id
            values = [:]
            invalidateDraft()
            message = L10n.string("project.workflow.imported", "Struktur als Vorlage importiert.")
            error = nil
        } catch {
            self.error = text(for: Task.isCancelled ? ProjectTemplateError.cancelled : error)
        }
    }

    private var customTemplates: [ProjectTemplateDefinition] {
        templates.filter { candidate in
            !ProjectTemplateCatalog.starters.contains(where: { starter in starter.id == candidate.id })
        }
    }

    private func begin(_ work: @escaping @MainActor () async -> Void) {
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
        if let error = error as? ProjectTemplateError {
            switch error {
            case .cancelled:
                return L10n.string("project.workflow.cancelled", "Projektvorgang abgebrochen.")
            case .invalidTemplate, .unsupportedTemplateVersion:
                return L10n.string("project.workflow.error.template", "Die Vorlage ist ungültig.")
            case .invalidProjectName:
                return L10n.string("project.workflow.error.name", "Der Projektname ist ungültig.")
            case .invalidVariable(let key), .missingVariable(let key):
                return L10n.format("project.workflow.error.variable", "Prüfe den Wert für %@.", key)
            case .destinationUnavailable, .destinationIsSymlink:
                return L10n.string("project.workflow.error.destination", "Der Zielordner ist nicht verfügbar.")
            case .nameConflict:
                return L10n.string("project.workflow.error.conflict", "Dieser Projektordner existiert bereits.")
            case .unsafePath, .symlinkDetected:
                return L10n.string("project.workflow.error.path", "Die Vorlage enthält einen unsicheren Pfad.")
            case .unsupportedImportedFile:
                return L10n.string("project.workflow.error.importFile", "Der Import enthält keine unterstützte UTF-8-Textdatei.")
            case .importLimitExceeded:
                return L10n.string("project.workflow.error.importLimit", "Der Strukturimport überschreitet die erlaubte Größe.")
            case .undoUnavailable:
                return L10n.string("project.workflow.error.undoUnavailable", "Dieser Vorgang kann nicht rückgängig gemacht werden.")
            case .undoRefusedBecauseChanged:
                return L10n.string("project.workflow.error.undoChanged", "Das Projekt wurde geändert und bleibt erhalten.")
            }
        }
        if let error = error as? LocalizedError, let description = error.errorDescription { return description }
        return L10n.string("project.workflow.error", "Der Projektvorgang konnte nicht abgeschlossen werden.")
    }
}
