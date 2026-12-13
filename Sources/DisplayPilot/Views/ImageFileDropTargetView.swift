import SwiftUI

struct ImageFileDropTargetView: View {
    @ObservedObject var coordinator: ProjectAssetPanelCoordinator
    @State private var isTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "tray.and.arrow.down").font(.title2.weight(.regular)).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.string("project.asset.drop.title", "Dateien oder Bilder hier ablegen"))
                    Text(L10n.string("project.asset.drop.detail", "Original kopieren, Webbild erstellen oder im Projekt ablegen."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if coordinator.isLoading { ProgressView().controlSize(.small) }
                Button(L10n.string("project.asset.drop.choose", "Dateien wählen")) { coordinator.chooseFiles() }
                    .disabled(coordinator.isLoading).accessibilityIdentifier("project-asset-choose-files")
            }
            if let error = coordinator.error { Text(error).font(.caption).foregroundStyle(.red) }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(isTargeted ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(isTargeted ? Color.accentColor : .primary.opacity(0.12)))
        .onDrop(of: ImageDropLoader.acceptedTypes, isTargeted: $isTargeted) { providers in coordinator.receive(providers) }
        .accessibilityIdentifier("project-asset-drop-target")
    }
}
