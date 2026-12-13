import SwiftUI

struct ClipboardSmartCollectionEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var collection: SmartCollectionRule
    @State private var additionalSourceApps: String
    @State private var pinnedScope: ClipboardSmartPinnedScope
    let sourceApplications: [ClipboardSourceApplication]
    let displays: [ClipboardSourceContext]
    let workspaces: [ClipboardSourceContext]
    let projects: [ClipboardSourceContext]
    let save: (SmartCollectionRule) -> Void

    init(
        collection: SmartCollectionRule,
        sourceApplications: [ClipboardSourceApplication],
        displays: [ClipboardSourceContext],
        workspaces: [ClipboardSourceContext],
        projects: [ClipboardSourceContext],
        save: @escaping (SmartCollectionRule) -> Void
    ) {
        _collection = State(initialValue: collection)
        let knownBundleIdentifiers = Set(sourceApplications.map(\.bundleIdentifier))
        _additionalSourceApps = State(initialValue: collection.sourceBundleIdentifiers
            .subtracting(knownBundleIdentifiers).sorted().joined(separator: ", "))
        _pinnedScope = State(initialValue: ClipboardSmartPinnedScope(collection.requiresPinned))
        self.sourceApplications = sourceApplications
        self.displays = displays
        self.workspaces = workspaces
        self.projects = projects
        self.save = save
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    categorySection
                    behaviorSection
                    appSection
                    contextSection(
                        title: L10n.string("clipboard.library.displays", "Displays"),
                        values: displays,
                        selection: $collection.displayIdentifiers
                    )
                    contextSection(
                        title: L10n.string("clipboard.library.workspaces", "Workspaces"),
                        values: workspaces,
                        selection: $collection.workspaceIdentifiers
                    )
                    contextSection(
                        title: L10n.string("clipboard.library.projects", "Projekte"),
                        values: projects,
                        selection: $collection.projectIdentifiers
                    )
                }
                .padding(20)
            }
            Divider()
            actions
        }
        .frame(width: 600, height: 620)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.string("clipboard.smartCollection.editor.title", "Intelligente Sammlung"))
                .font(.title3.weight(.semibold))
            LabeledContent(L10n.string("common.name", "Name")) {
                TextField(
                    L10n.string("clipboard.smartCollection.editor.name", "Zum Beispiel Projekt-Links"),
                    text: $collection.name
                )
                .frame(width: 330)
            }
        }
        .padding(20)
    }

    private var categorySection: some View {
        filterGroup(L10n.string("clipboard.smartCollection.editor.categories", "Kategorien")) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), alignment: .leading, spacing: 8) {
                ForEach(ClipboardClassification.allCases, id: \.self) { classification in
                    Toggle(classification.localizedTitle, isOn: setBinding(
                        classification,
                        in: $collection.classifications
                    ))
                    .toggleStyle(.checkbox)
                    .lineLimit(1)
                }
            }
        }
    }

    private var behaviorSection: some View {
        filterGroup(L10n.string("clipboard.smartCollection.editor.behavior", "Verhalten")) {
            Picker(L10n.string("clipboard.smartCollection.editor.period", "Zeitraum"), selection: $collection.dateScope) {
                ForEach(ClipboardSmartDateScope.allCases) { Text($0.localizedTitle).tag($0) }
            }
            Picker(L10n.string("clipboard.smartCollection.editor.pinned", "Angeheftet"), selection: $pinnedScope) {
                ForEach(ClipboardSmartPinnedScope.allCases) { Text($0.localizedTitle).tag($0) }
            }
        }
    }

    @ViewBuilder
    private var appSection: some View {
        filterGroup(L10n.string("clipboard.smartCollection.editor.sourceApps", "Quell-Apps")) {
            if !sourceApplications.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 2), alignment: .leading, spacing: 8) {
                    ForEach(sourceApplications) { application in
                        Toggle(application.name, isOn: setBinding(
                            application.bundleIdentifier,
                            in: $collection.sourceBundleIdentifiers
                        ))
                        .toggleStyle(.checkbox)
                        .lineLimit(1)
                        .help(application.bundleIdentifier)
                    }
                }
            }
            TextField(
                L10n.string("clipboard.smartCollection.editor.apps", "Weitere App-Bundle-IDs, durch Komma getrennt"),
                text: $additionalSourceApps
            )
        }
    }

    @ViewBuilder
    private func contextSection(
        title: String,
        values: [ClipboardSourceContext],
        selection: Binding<Set<String>>
    ) -> some View {
        if !values.isEmpty {
            filterGroup(title) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 2), alignment: .leading, spacing: 8) {
                    ForEach(values) { value in
                        Toggle(value.name, isOn: setBinding(value.id, in: selection))
                            .toggleStyle(.checkbox)
                            .lineLimit(1)
                            .help(value.name)
                    }
                }
            }
        }
    }

    private func filterGroup<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content()
        }
    }

    private var actions: some View {
        HStack {
            Spacer()
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) { dismiss() }
            Button(L10n.string("common.save", "Speichern")) {
                let knownBundleIdentifiers = Set(sourceApplications.map(\.bundleIdentifier))
                collection.replaceAdditionalSourceBundleIdentifiers(
                    known: knownBundleIdentifiers,
                    additional: commaSeparatedIdentifiers(additionalSourceApps)
                )
                collection.requiresPinned = pinnedScope.value
                save(collection)
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .disabled(collection.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(16)
    }

    private func setBinding<Value: Hashable>(_ value: Value, in set: Binding<Set<Value>>) -> Binding<Bool> {
        Binding(
            get: { set.wrappedValue.contains(value) },
            set: { enabled in
                if enabled {
                    set.wrappedValue.insert(value)
                } else {
                    set.wrappedValue.remove(value)
                }
            }
        )
    }

    private func commaSeparatedIdentifiers(_ value: String) -> Set<String> {
        Set(value.split(separator: ",").compactMap {
            let trimmed = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        })
    }
}
