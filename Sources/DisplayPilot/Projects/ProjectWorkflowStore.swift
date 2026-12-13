import AppKit
import Combine
import Foundation
import SwiftUI

@MainActor
final class ProjectWorkflowStore: ObservableObject {
    typealias SceneApplying = @MainActor (WorkspaceProfile) async throws -> Void
    typealias FeatureAccessProvider = @MainActor () -> Bool

    @Published var templates = ProjectTemplateCatalog.starters
    @Published private(set) var workspaceProfiles: [WorkspaceProfile]
    @Published var selectedTemplateID = ProjectTemplateCatalog.websiteStarter.id
    @Published var projectName = ""
    @Published var values = [String: String]()
    @Published private(set) var destinationURL: URL?
    @Published var selectedWorkspaceProfileID: String?
    @Published var clipboardCollections: [ClipboardCollection] = []
    @Published var selectedClipboardCollectionID: String?
    @Published var preview: ProjectTemplatePreview?
    @Published var receipt: ProjectTemplateCreationReceipt?
    @Published var isWorking = false
    @Published var message: String?
    @Published var error: String?

    let service = ProjectTemplateService()
    let catalogStore = ProjectTemplateCatalogStore()
    var sceneApplying: SceneApplying?
    var featureAccessProvider: FeatureAccessProvider
    var previewInput: ProjectWorkflowInput?
    var receiptBookmarkData: Data?
    var operation: Task<Void, Never>?
    var operationID: UUID?
    var activePicker: NSOpenPanel?
    private let bookmarkDefaultsKey = "projectWorkflow.destinationBookmark.v1"

    init(
        workspaceProfiles: [WorkspaceProfile] = [],
        featureAccessProvider: @escaping FeatureAccessProvider = { false },
        sceneApplying: SceneApplying? = nil
    ) {
        self.workspaceProfiles = workspaceProfiles
        self.featureAccessProvider = featureAccessProvider
        self.sceneApplying = sceneApplying
        restoreDestination()
    }

    var hasProjectAccess: Bool { featureAccessProvider() }
    var selectedTemplate: ProjectTemplateDefinition? { templates.first { $0.id == selectedTemplateID } }

    /// W6 resolves this bookmark and starts security-scoped access before writing.
    var projectAssetDestinationURL: URL? {
        guard hasProjectAccess, let receipt, let data = receiptBookmarkData else { return nil }
        var stale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ), !stale, url.standardizedFileURL == receipt.createdRootURL.standardizedFileURL else { return nil }
        return url
    }

    var projectAssetDestinationBookmark: Data? {
        projectAssetDestinationURL == nil ? nil : receiptBookmarkData
    }

    var projectNameBinding: Binding<String> {
        Binding(get: { self.projectName }, set: { self.updateProjectName($0) })
    }

    func configure(
        workspaceProfiles: [WorkspaceProfile],
        featureAccessProvider: @escaping FeatureAccessProvider,
        sceneApplying: SceneApplying?
    ) {
        cancelCurrentOperation()
        self.workspaceProfiles = workspaceProfiles
        self.featureAccessProvider = featureAccessProvider
        self.sceneApplying = sceneApplying
        retainSelectedWorkspaceProfile()
    }

    func updateWorkspaceProfiles(_ profiles: [WorkspaceProfile]) {
        workspaceProfiles = profiles
        retainSelectedWorkspaceProfile()
    }

    func chooseDestination() {
        guard requireAccess(), !isWorking else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        activePicker = panel
        defer { activePicker = nil }
        guard panel.runModal() == .OK, hasProjectAccess, let url = panel.url else { return }
        setDestination(url)
    }

    func selectTemplate(_ id: String) {
        guard !isWorking, selectedTemplateID != id, templates.contains(where: { $0.id == id }) else { return }
        selectedTemplateID = id
        values = [:]
        invalidateDraft()
    }

    func updateProjectName(_ name: String) {
        guard !isWorking else { return }
        projectName = name
        invalidateDraft()
    }

    func valueBinding(for key: String) -> Binding<String> {
        Binding(get: { self.values[key, default: ""] }, set: { self.updateValue($0, for: key) })
    }

    func dismissPreview() {
        guard !isWorking else { return }
        preview = nil
        previewInput = nil
        error = nil
    }

    func revealCreatedProject() {
        guard requireAccess(), let url = receipt?.createdRootURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func invalidateDraft() {
        preview = nil
        previewInput = nil
        receipt = nil
        receiptBookmarkData = nil
        message = nil
    }

    func setDestination(_ url: URL) {
        do {
            let data = try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(data, forKey: bookmarkDefaultsKey)
            destinationURL = url
            invalidateDraft()
        } catch { self.error = text(for: error) }
    }

    func request() -> (ProjectTemplateRequest, ProjectWorkflowInput)? {
        guard let template = selectedTemplate, let destinationURL else {
            error = L10n.string("project.workflow.destination.required", "Wähle einen Zielordner.")
            return nil
        }
        let request = ProjectTemplateRequest(
            template: template,
            values: .init(projectName: projectName, values: values),
            destinationDirectory: destinationURL
        )
        return (request, ProjectWorkflowInput(request))
    }

    func matchesCurrent(_ input: ProjectWorkflowInput) -> Bool {
        input.templateID == selectedTemplateID && input.projectName == projectName &&
            input.values == values && input.destinationURL == destinationURL?.standardizedFileURL
    }

    func saveReceiptBookmark(for root: URL) {
        guard let destinationURL else { return }
        let didAccess = destinationURL.startAccessingSecurityScopedResource()
        defer { if didAccess { destinationURL.stopAccessingSecurityScopedResource() } }
        receiptBookmarkData = try? root.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    private func updateValue(_ value: String, for key: String) {
        guard !isWorking else { return }
        values[key] = value
        invalidateDraft()
    }

    private func restoreDestination() {
        guard let data = UserDefaults.standard.data(forKey: bookmarkDefaultsKey) else { return }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale) else { return }
        destinationURL = url
        if stale { setDestination(url) }
    }

    private func retainSelectedWorkspaceProfile() {
        guard workspaceProfiles.contains(where: { $0.id == selectedWorkspaceProfileID }) else {
            selectedWorkspaceProfileID = nil
            return
        }
    }

    func requireAccess() -> Bool {
        guard hasProjectAccess else {
            error = L10n.string("project.workflow.error.access", "Projektfunktionen sind in dieser Sitzung nicht verfügbar.")
            return false
        }
        return true
    }
}
