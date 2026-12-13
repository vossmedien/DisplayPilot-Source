import SwiftUI

struct ProjectWorkflowCreationView: View {
    @ObservedObject var store: ProjectWorkflowStore

    var body: some View {
        Form {
            Section(L10n.string("project.workflow.template", "Vorlage")) {
                Picker("", selection: Binding(get: { store.selectedTemplateID }, set: { store.selectTemplate($0) })) {
                    ForEach(store.templates) { template in
                        Text(template.title).tag(template.id)
                    }
                }
                .labelsHidden()
                if let template = store.selectedTemplate {
                    Text(template.summary).foregroundStyle(.secondary)
                }
                Button(L10n.string("project.workflow.import", "Struktur importieren")) {
                    store.beginStructureImport()
                }
                .disabled(store.isWorking || !store.hasProjectAccess)
            }
            .disabled(store.isWorking || !store.hasProjectAccess)

            Section(L10n.string("project.workflow.details", "Projektdaten")) {
                TextField(L10n.string("project.workflow.name", "Projektname"), text: store.projectNameBinding)
                if let template = store.selectedTemplate {
                    ForEach(template.variables) { variable in
                        TextField(variable.title, text: store.valueBinding(for: variable.key))
                    }
                }
            }
            .disabled(store.isWorking || !store.hasProjectAccess)

            Section(L10n.string("project.workflow.destination", "Zielordner")) {
                HStack {
                    Text(store.destinationURL?.path ?? L10n.string("project.workflow.destination.none", "Kein Ordner gewählt"))
                        .lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button(L10n.string("project.workflow.destination.choose", "Ordner wählen")) {
                        store.chooseDestination()
                    }
                }
            }
            .disabled(store.isWorking || !store.hasProjectAccess)

            Section(L10n.string("project.workflow.preview", "Vorschau")) {
                Button(L10n.string("project.workflow.preview.refresh", "Vorschau aktualisieren")) {
                    store.beginPreview()
                }
                .disabled(store.isWorking || !store.hasProjectAccess || store.destinationURL == nil)
                previewContent
            }

            if !store.workspaceProfiles.isEmpty {
                Section(L10n.string("project.workflow.scene", "Workspace-Szene")) {
                    Picker(L10n.string("project.workflow.scene.optional", "Nach Erstellung anwenden"), selection: $store.selectedWorkspaceProfileID) {
                        Text(L10n.string("project.workflow.scene.none", "Keine Szene anwenden")).tag(String?.none)
                        ForEach(store.workspaceProfiles) { profile in Text(profile.name).tag(Optional(profile.id)) }
                    }
                    if let profile = store.workspaceProfiles.first(where: { $0.id == store.selectedWorkspaceProfileID }) {
                        ForEach(profile.scene.launchItems.filter { $0.isEnabled && $0.kind == .url }) { item in
                            Label(item.title.isEmpty ? item.target : item.title, systemImage: "link")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                    }
                }
                .disabled(store.isWorking || !store.hasProjectAccess)
            }

            if !store.clipboardCollections.isEmpty {
                Section(L10n.string("project.workflow.collection", "Clipboard-Sammlung")) {
                    Picker(L10n.string("project.workflow.collection.optional", "Mit diesem Projekt verwenden"), selection: $store.selectedClipboardCollectionID) {
                        Text(L10n.string("project.workflow.collection.none", "Keine Sammlung")).tag(String?.none)
                        ForEach(store.clipboardCollections) { collection in
                            Text(collection.name).tag(Optional(collection.id))
                        }
                    }
                }.disabled(store.isWorking || !store.hasProjectAccess)
            }

            if let message = store.message { Text(message).foregroundStyle(.green) }
            if let error = store.error { Text(error).foregroundStyle(.red) }

            if store.receipt != nil { receiptActions }

            Section {
                HStack {
                    Button(L10n.string("project.workflow.create", "Projekt erstellen")) {
                        store.beginCreation()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isWorking || !store.hasProjectAccess || store.preview?.destinationState != .available)
                    if store.preview != nil && !store.isWorking {
                        Button(L10n.string("project.workflow.preview.dismiss", "Abbrechen")) { store.dismissPreview() }
                    }
                    if store.isWorking {
                        Button(L10n.string("project.workflow.cancel", "Abbrechen")) {
                            store.cancelCurrentOperation()
                        }
                    }
                }
            }
        }
        .task { await store.loadCatalog() }
    }

    private var receiptActions: some View {
        Section {
            HStack {
                Button(L10n.string("project.workflow.reveal", "Im Finder zeigen")) { store.revealCreatedProject() }
                Button(L10n.string("project.asset.title", "Dateien ablegen")) {
                    let result = DisplayPilotActionRuntime.shared.execute(.showProjectAssets)
                    if !result.succeeded { store.error = result.message }
                }
            }
            if let collectionID = store.selectedClipboardCollectionID {
                Button(L10n.string("project.workflow.collection.open", "Sammlung öffnen")) {
                    let result = DisplayPilotActionRuntime.shared.execute(.openClipboardCollection(collectionID: collectionID))
                    if !result.succeeded { store.error = result.message }
                }
            }
            Button(L10n.string("project.workflow.undo", "Erstellung rückgängig")) { store.beginUndo() }
        }.disabled(store.isWorking || !store.hasProjectAccess)
    }

    @ViewBuilder private var previewContent: some View {
        if let preview = store.preview {
            Text(preview.targetURL.path).font(.caption).textSelection(.enabled)
            switch preview.destinationState {
            case .available:
                Label(L10n.string("project.workflow.preview.available", "Ziel ist verfügbar."), systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
            case .nameConflict:
                Label(L10n.string("project.workflow.preview.conflict", "Ein Ordner mit diesem Namen existiert bereits."), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            case .inaccessible:
                Label(L10n.string("project.workflow.preview.inaccessible", "Der Zielordner ist nicht erreichbar."), systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
            }
            ForEach(preview.entries) { entry in
                DisclosureGroup(entry.relativePath) {
                    if let contents = entry.textContents {
                        Text(contents).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    }
                }
                .font(.caption)
            }
        }
    }
}
