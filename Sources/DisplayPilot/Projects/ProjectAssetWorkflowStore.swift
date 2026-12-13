import AppKit
import Combine
import Foundation
import SwiftUI

enum ProjectAssetWorkflowRecipeKind: String, CaseIterable, Identifiable {
    case originalCopy
    case webImage
    case projectShare

    var id: String { rawValue }
}

struct ProjectAssetWorkflowItem: Identifiable, Equatable {
    let sourceURL: URL
    var requestedName: String

    var id: String { sourceURL.standardizedFileURL.absoluteString }
}

@MainActor
final class ProjectAssetWorkflowStore: ObservableObject {
    typealias FeatureAccessProvider = @MainActor () -> Bool

    @Published var items: [ProjectAssetWorkflowItem]
    @Published private(set) var destinationURL: URL?
    @Published var recipeKind: ProjectAssetWorkflowRecipeKind = .originalCopy
    @Published var webMaximumPixelDimension = 2_048
    @Published var webFormat: ProjectAssetWebImageFormat = .automatic
    @Published var stripsMetadata = true
    @Published var jpegQuality = 0.84
    @Published var previews = [ProjectAssetPreview]()
    @Published var receipts = [ProjectAssetReceipt]()
    @Published var isWorking = false
    @Published var message: String?
    @Published var error: String?

    let service = ProjectAssetService()
    var featureAccessProvider: FeatureAccessProvider
    var previewInput: ProjectAssetWorkflowInput?
    var operation: Task<Void, Never>?
    var operationID: UUID?
    private var activePicker: NSOpenPanel?
    private let bookmarkDefaultsKey = "projectAssetWorkflow.destinationBookmark.v1"
    private let bookmarkDefaults: UserDefaults
    init(
        sourceURLs: [URL],
        suggestedDestination: URL? = nil,
        bookmarkDefaults: UserDefaults = .standard,
        accessProvider: @escaping FeatureAccessProvider = { false }
    ) {
        let uniqueSources = sourceURLs.uniqueStandardizedURLs
        self.items = uniqueSources.count <= 8 ? Self.items(from: uniqueSources) : []
        self.featureAccessProvider = accessProvider
        self.bookmarkDefaults = bookmarkDefaults
        if uniqueSources.count > 8 {
            self.error = L10n.string("project.asset.workflow.error.sourceLimit", "Wähle höchstens acht Dateien.")
        }
        if let suggestedDestination {
            setDestination(suggestedDestination)
        } else {
            restoreDestination()
        }
    }

    var hasAssetAccess: Bool { featureAccessProvider() }
    var currentRecipe: ProjectAssetRecipe {
        switch recipeKind {
        case .originalCopy: .originalCopy
        case .projectShare: .projectShare
        case .webImage:
            .webImage(.init(
                maximumPixelDimension: webMaximumPixelDimension,
                format: webFormat,
                stripMetadata: stripsMetadata,
                jpegQuality: jpegQuality
            ))
        }
    }

    var canCreate: Bool { !isWorking && hasValidPreview }
    var hasValidPreview: Bool {
        hasAssetAccess && !items.isEmpty && previews.count == items.count &&
            previews.allSatisfy { $0.destinationState == .available } && hasUniquePreviewTargets
    }

    func configureAccess(_ accessProvider: @escaping FeatureAccessProvider) {
        featureAccessProvider = accessProvider
        if !hasAssetAccess { handleAccessLoss() }
    }

    func handleAccessLoss() {
        cancelCurrentOperation()
        error = L10n.string("project.asset.workflow.error.access", "Dateiablage ist in dieser Sitzung nicht verfügbar.")
    }

    func replaceSourceURLs(_ urls: [URL]) {
        guard !isWorking else { return }
        let uniqueSources = urls.uniqueStandardizedURLs
        guard uniqueSources.count <= 8 else {
            items = []
            invalidateDraft()
            error = L10n.string("project.asset.workflow.error.sourceLimit", "Wähle höchstens acht Dateien.")
            return
        }
        items = Self.items(from: uniqueSources)
        invalidateDraft()
    }

    func chooseDestination() {
        guard requireAccess(), !isWorking else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        activePicker = panel
        defer { activePicker = nil }
        guard panel.runModal() == .OK, hasAssetAccess, let url = panel.url else { return }
        setDestination(url)
    }

    func nameBinding(for item: ProjectAssetWorkflowItem) -> Binding<String> {
        Binding(get: { item.requestedName }, set: { self.updateName($0, for: item.id) })
    }

    func selectRecipe(_ recipe: ProjectAssetWorkflowRecipeKind) {
        guard !isWorking else { return }
        recipeKind = recipe
        invalidateDraft()
    }

    func dismissPreview() {
        guard !isWorking else { return }
        previews = []
        previewInput = nil
        error = nil
    }

    func reveal(_ receipt: ProjectAssetReceipt) {
        guard requireAccess(), receipts.contains(receipt) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([receipt.outputURL])
    }

    func cancelCurrentOperation() {
        activePicker?.cancel(nil)
        operation?.cancel()
    }

    func beginPreview() { begin { [weak self] in await self?.previewAssets() } }
    func beginCreation() { begin { [weak self] in await self?.createAssets() } }
    func beginUndo() { begin { [weak self] in await self?.undoAssets() } }

    func updateWebMaximumPixelDimension(_ value: Int) {
        guard !isWorking else { return }
        webMaximumPixelDimension = value
        invalidateDraft()
    }

    func updateWebFormat(_ value: ProjectAssetWebImageFormat) {
        guard !isWorking else { return }
        webFormat = value
        invalidateDraft()
    }

    func updateStripsMetadata(_ value: Bool) {
        guard !isWorking else { return }
        stripsMetadata = value
        invalidateDraft()
    }

    func updateJPEGQuality(_ value: Double) {
        guard !isWorking else { return }
        jpegQuality = value
        invalidateDraft()
    }

    func invalidateDraft() {
        previews = []
        previewInput = nil
        receipts = []
        message = nil
    }

    func requestInput() -> ([ProjectAssetRequest], ProjectAssetWorkflowInput)? {
        guard let destinationURL, !items.isEmpty else {
            error = L10n.string("project.asset.workflow.error.destinationRequired", "Wähle Dateien und einen Zielordner.")
            return nil
        }
        let recipe = currentRecipe
        let requests = items.map { ProjectAssetRequest(
            sourceURL: $0.sourceURL, destinationDirectory: destinationURL,
            requestedName: $0.requestedName, recipe: recipe
        ) }
        return (requests, ProjectAssetWorkflowInput(requests: requests))
    }

    func matchesCurrent(_ input: ProjectAssetWorkflowInput) -> Bool {
        guard let (_, current) = requestInput() else { return false }
        return input == current
    }

    func requireAccess() -> Bool {
        guard hasAssetAccess else {
            error = L10n.string("project.asset.workflow.error.access", "Dateiablage ist in dieser Sitzung nicht verfügbar.")
            return false
        }
        return true
    }

    private func updateName(_ value: String, for id: String) {
        guard !isWorking, let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].requestedName = value
        invalidateDraft()
    }

    func setDestination(_ url: URL) {
        do {
            let data = try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
            bookmarkDefaults.set(data, forKey: bookmarkDefaultsKey)
            destinationURL = url
            invalidateDraft()
        } catch { self.error = text(for: error) }
    }

    private func restoreDestination() {
        guard let data = bookmarkDefaults.data(forKey: bookmarkDefaultsKey) else { return }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale) else { return }
        destinationURL = url
        if stale { setDestination(url) }
    }

    private static func items(from urls: [URL]) -> [ProjectAssetWorkflowItem] {
        urls.map { url in
            ProjectAssetWorkflowItem(sourceURL: url, requestedName: url.deletingPathExtension().lastPathComponent)
        }
    }
}
