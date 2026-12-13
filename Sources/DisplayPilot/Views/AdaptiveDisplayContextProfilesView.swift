import SwiftUI

struct AdaptiveDisplayContextProfilesView: View {
    @ObservedObject var store: AdaptiveDisplayStore
    @State private var appBundleDraft = ""
    @State private var workspaceDraft = ""
    @State private var profileBrightness = 0.7

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.string("adaptive.contextProfiles", "App- und Workspace-Profile"))
                .font(.subheadline.weight(.semibold))
            HStack {
                TextField("Bundle ID", text: $appBundleDraft)
                TextField("Workspace ID", text: $workspaceDraft)
                Slider(value: $profileBrightness, in: 0...1).frame(width: 120)
                Text("\(Int((profileBrightness * 100).rounded())) %").monospacedDigit()
                Button(L10n.string("general.add", "Hinzufügen")) { addContextProfile() }
                    .disabled(appBundleDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                              workspaceDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            ForEach(rows) { row in
                HStack {
                    Image(systemName: row.image)
                    Text(row.id).font(.caption.monospaced())
                    Spacer()
                    Text("\(Int((row.value * 100).rounded())) %").monospacedDigit()
                    Button(role: .destructive) { remove(row) } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(L10n.string("adaptive.profile.remove", "Helligkeitsprofil entfernen"))
                }
            }
        }
    }

    private var rows: [AdaptiveDisplayContextProfileRow] {
        store.settings.brightnessByBundleIdentifier.map {
            AdaptiveDisplayContextProfileRow(id: $0.key, value: $0.value, image: "app", isApp: true)
        } + store.settings.brightnessByWorkspaceID.map {
            AdaptiveDisplayContextProfileRow(
                id: $0.key,
                value: $0.value,
                image: "rectangle.connected.to.line.below",
                isApp: false
            )
        }
    }

    private func addContextProfile() {
        store.updateSettings { settings in
            let app = appBundleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            let workspace = workspaceDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            if !app.isEmpty { settings.brightnessByBundleIdentifier[app] = profileBrightness }
            if !workspace.isEmpty { settings.brightnessByWorkspaceID[workspace] = profileBrightness }
        }
        appBundleDraft = ""
        workspaceDraft = ""
    }

    private func remove(_ row: AdaptiveDisplayContextProfileRow) {
        store.updateSettings { settings in
            if row.isApp { settings.brightnessByBundleIdentifier[row.id] = nil }
            else { settings.brightnessByWorkspaceID[row.id] = nil }
        }
    }
}

private struct AdaptiveDisplayContextProfileRow: Identifiable {
    let id: String
    let value: Double
    let image: String
    let isApp: Bool
}
