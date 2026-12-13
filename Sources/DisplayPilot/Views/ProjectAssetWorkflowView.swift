import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ProjectAssetWorkflowView: View {
    @ObservedObject var store: ProjectAssetWorkflowStore
    let onOpenImage: (URL) -> Void
    let onClose: () -> Void

    init(store: ProjectAssetWorkflowStore, onOpenImage: @escaping (URL) -> Void = { _ in }, onClose: @escaping () -> Void = {}) {
        self.store = store
        self.onOpenImage = onOpenImage
        self.onClose = onClose
    }

    var body: some View {
        Form {
            Section(L10n.string("project.asset.workflow.files", "Dateien")) {
                ForEach(store.items) { item in
                    HStack {
                        Text(item.sourceURL.lastPathComponent).lineLimit(1)
                        TextField(L10n.string("project.asset.workflow.name", "Ausgabename"), text: store.nameBinding(for: item))
                        if UTType(filenameExtension: item.sourceURL.pathExtension)?.conforms(to: .image) == true {
                            Button { onOpenImage(item.sourceURL) } label: { Image(systemName: "photo") }
                            .help(L10n.string("image.actions.open", "Bildaktionen öffnen"))
                            .accessibilityLabel(L10n.string("image.actions.open", "Bildaktionen öffnen"))
                            .accessibilityIdentifier("project-asset-image-actions")
                        }
                    }
                }
            }
            .disabled(store.isWorking || !store.hasAssetAccess)

            Section(L10n.string("project.asset.workflow.destination", "Zielordner")) {
                HStack {
                    Text(store.destinationURL?.path ?? L10n.string("project.asset.workflow.destination.none", "Kein Ordner gewählt"))
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button(L10n.string("project.asset.workflow.destination.choose", "Ordner wählen")) {
                        store.chooseDestination()
                    }
                }
            }
            .disabled(store.isWorking || !store.hasAssetAccess)

            Section(L10n.string("project.asset.workflow.recipe", "Rezept")) {
                Picker("", selection: Binding(get: { store.recipeKind }, set: { store.selectRecipe($0) })) {
                    Text(L10n.string("project.asset.workflow.recipe.original", "Original kopieren"))
                        .tag(ProjectAssetWorkflowRecipeKind.originalCopy)
                    Text(L10n.string("project.asset.workflow.recipe.web", "Webbild"))
                        .tag(ProjectAssetWorkflowRecipeKind.webImage)
                    Text(L10n.string("project.asset.workflow.recipe.share", "Projektfreigabe"))
                        .tag(ProjectAssetWorkflowRecipeKind.projectShare)
                }
                .labelsHidden()
                if store.recipeKind == .webImage { webImageOptions }
                if store.recipeKind == .projectShare {
                    Text(L10n.string("project.asset.workflow.share.detail", "Bilder bis 4096 Pixel ohne Metadaten; andere Dateien als Originalkopie."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .disabled(store.isWorking || !store.hasAssetAccess)

            Section(L10n.string("project.asset.workflow.preview", "Vorschau")) {
                Button(L10n.string("project.asset.workflow.preview.refresh", "Vorschau aktualisieren")) {
                    store.beginPreview()
                }
                .disabled(store.isWorking || !store.hasAssetAccess || store.destinationURL == nil || store.items.isEmpty)
                previewContent
            }

            if let message = store.message { Text(message).foregroundStyle(.green) }
            if let error = store.error { Text(error).foregroundStyle(.red) }

            if !store.receipts.isEmpty {
                Section(L10n.string("project.asset.workflow.outputs", "Abgelegte Dateien")) {
                    ForEach(store.receipts, id: \.id) { receipt in
                        HStack {
                            Text(receipt.outputURL.lastPathComponent).lineLimit(1)
                            Spacer()
                            Button(L10n.string("project.asset.workflow.reveal", "Im Finder zeigen")) {
                                store.reveal(receipt)
                            }
                        }
                        .onDrag {
                            guard store.hasAssetAccess else { return NSItemProvider() }
                            return NSItemProvider(contentsOf: receipt.outputURL) ?? NSItemProvider()
                        }
                    }
                }
            }

            Section {
                HStack {
                    Button(L10n.string("project.asset.workflow.create", "Dateien ablegen")) {
                        store.beginCreation()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!store.canCreate)
                    if !store.previews.isEmpty {
                        Button(L10n.string("project.asset.workflow.preview.dismiss", "Abbrechen")) {
                            store.dismissPreview()
                        }
                        .disabled(store.isWorking)
                    }
                    if !store.receipts.isEmpty {
                        Button(L10n.string("project.asset.workflow.undo", "Eigene Ablagen rückgängig")) {
                            store.beginUndo()
                        }
                        .disabled(store.isWorking || !store.hasAssetAccess)
                    }
                    if store.isWorking {
                        Button(L10n.string("project.asset.workflow.cancel", "Abbrechen")) {
                            store.cancelCurrentOperation()
                        }
                    }
                    Button(L10n.string("project.asset.workflow.close", "Schließen")) {
                        store.cancelCurrentOperation()
                        onClose()
                    }
                }
            }
        }
    }

    private var webImageOptions: some View {
        Group {
            Stepper(
                L10n.format("project.asset.workflow.web.dimension", "Maximal %d Pixel", store.webMaximumPixelDimension),
                value: Binding(get: { store.webMaximumPixelDimension }, set: { store.updateWebMaximumPixelDimension($0) }),
                in: 64...4_096,
                step: 64
            )
            Picker(L10n.string("project.asset.workflow.web.format", "Format"), selection: Binding(get: { store.webFormat }, set: { store.updateWebFormat($0) })) {
                Text(L10n.string("project.asset.workflow.web.automatic", "Automatisch")).tag(ProjectAssetWebImageFormat.automatic)
                Text("PNG").tag(ProjectAssetWebImageFormat.png)
                Text("JPEG").tag(ProjectAssetWebImageFormat.jpeg)
            }
            Toggle(L10n.string("project.asset.workflow.web.stripMetadata", "Metadaten entfernen"), isOn: Binding(get: { store.stripsMetadata }, set: { store.updateStripsMetadata($0) }))
            Slider(value: Binding(get: { store.jpegQuality }, set: { store.updateJPEGQuality($0) }), in: 0.5...0.95) {
                Text(L10n.string("project.asset.workflow.web.jpegQuality", "JPEG-Qualität"))
            }
        }
    }

    @ViewBuilder private var previewContent: some View {
        ForEach(store.previews, id: \.targetURL) { preview in
            VStack(alignment: .leading, spacing: 3) {
                Text(preview.targetURL.path).font(.caption).textSelection(.enabled)
                Text(sourceDescription(preview)).font(.caption2)
                switch preview.destinationState {
                case .available:
                    Label(L10n.string("project.asset.workflow.preview.available", "Ziel ist verfügbar."), systemImage: "checkmark.circle")
                        .foregroundStyle(.green)
                case .nameConflict:
                    Label(L10n.string("project.asset.workflow.preview.conflict", "Eine Datei mit diesem Namen existiert bereits."), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                case .inaccessible:
                    Label(L10n.string("project.asset.workflow.preview.inaccessible", "Der Zielordner ist nicht erreichbar."), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }
            }
        }
    }

    private func sourceDescription(_ preview: ProjectAssetPreview) -> String {
        let bytes = ByteCountFormatter.string(fromByteCount: preview.sourceByteCount, countStyle: .file)
        if let size = preview.imagePixelSize {
            return L10n.format("project.asset.workflow.preview.imageSource", "Quelle: %@ · %d × %d px", bytes, size.width, size.height)
        }
        return L10n.format("project.asset.workflow.preview.fileSource", "Quelle: %@", bytes)
    }
}
