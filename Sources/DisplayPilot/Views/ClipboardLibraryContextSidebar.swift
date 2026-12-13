import SwiftUI

struct ClipboardLibraryContextSections: View {
    @ObservedObject var store: ClipboardLibraryStore
    @State private var applicationsExpanded = false
    @State private var displaysExpanded = false
    @State private var workspacesExpanded = false
    @State private var projectsExpanded = true

    var body: some View {
        if !store.sourceApplications.isEmpty {
            sectionHeader(
                L10n.string("clipboard.library.apps", "Apps"),
                isExpanded: $applicationsExpanded
            )
            if applicationsExpanded {
                ForEach(store.sourceApplications) { application in
                    ClipboardLibrarySidebarRow(
                        title: application.name,
                        systemImage: "app",
                        isSelected: store.selection == .sourceApplication(application.id)
                    ) { store.select(.sourceApplication(application.id)) }
                    .help(application.bundleIdentifier)
                }
            }
        }
        contextSection(
            title: L10n.string("clipboard.library.displays", "Displays"),
            systemImage: "display",
            values: store.sourceDisplays,
            isExpanded: $displaysExpanded,
            selection: ClipboardLibrarySelection.display
        )
        contextSection(
            title: L10n.string("clipboard.library.workspaces", "Workspaces"),
            systemImage: "rectangle.connected.to.line.below",
            values: store.sourceWorkspaces,
            isExpanded: $workspacesExpanded,
            selection: ClipboardLibrarySelection.workspace
        )
        contextSection(
            title: L10n.string("clipboard.library.projects", "Projekte"),
            systemImage: "folder.badge.gearshape",
            values: store.sourceProjects,
            isExpanded: $projectsExpanded,
            selection: ClipboardLibrarySelection.project
        )
    }

    @ViewBuilder
    private func contextSection(
        title: String,
        systemImage: String,
        values: [ClipboardSourceContext],
        isExpanded: Binding<Bool>,
        selection: @escaping (String) -> ClipboardLibrarySelection
    ) -> some View {
        if !values.isEmpty {
            sectionHeader(title, isExpanded: isExpanded)
            if isExpanded.wrappedValue {
                ForEach(values) { value in
                    ClipboardLibrarySidebarRow(
                        title: value.name,
                        systemImage: systemImage,
                        isSelected: store.selection == selection(value.id)
                    ) { store.select(selection(value.id)) }
                    .help(value.name)
                }
            }
        }
    }

    private func sectionHeader(_ title: String, isExpanded: Binding<Bool>) -> some View {
        Button { isExpanded.wrappedValue.toggle() } label: {
            HStack(spacing: 6) {
                Text(title.uppercased())
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .rotationEffect(.degrees(isExpanded.wrappedValue ? 90 : 0))
            }
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 8)
        .padding(.top, 12)
        .padding(.bottom, 3)
        .accessibilityValue(isExpanded.wrappedValue
            ? L10n.string("common.expanded", "Ausgeklappt")
            : L10n.string("common.collapsed", "Eingeklappt"))
    }
}
