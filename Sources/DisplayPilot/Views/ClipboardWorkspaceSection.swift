import SwiftUI

struct ClipboardWorkspaceSection: View {
    @ObservedObject var settingsStore: DisplayPilotSettingsStore
    @ObservedObject var captureStore: ClipboardCaptureStore
    @ObservedObject var shelfStore: ClipboardShelfStore
    @ObservedObject var libraryStore: ClipboardLibraryStore
    @ObservedObject var syncStore: ClipboardSyncStore
    @ObservedObject var textExpansionCoordinator: ClipboardTextExpansionCoordinator
    @ObservedObject var permissionStore: PermissionStore
    @ObservedObject var hotKeyStore: HotKeyStore
    @ObservedObject var automationStore: AutomationStore
    let sensitiveVault: any SensitiveClipboardVaultStoring
    @Environment(\.settingsFeatureFocus) private var focusedFeatureID
    @State private var selectedMode: ClipboardWorkspaceMode?

    private var mode: ClipboardWorkspaceMode {
        selectedMode ?? (focusedFeatureID == nil ? .library : .settings)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("", selection: Binding(get: { mode }, set: { selectedMode = $0 })) {
                Label(L10n.string("clipboard.workspace.library", "Bibliothek"), systemImage: "square.grid.2x2")
                    .tag(ClipboardWorkspaceMode.library)
                Label(L10n.string("clipboard.workspace.settings", "Einstellungen"), systemImage: "slider.horizontal.3")
                    .tag(ClipboardWorkspaceMode.settings)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(maxWidth: 360)

            switch mode {
            case .library:
                ClipboardLibraryView(store: libraryStore, syncStore: syncStore)
            case .settings:
                ClipboardSettingsSection(
                    settingsStore: settingsStore,
                    captureStore: captureStore,
                    shelfStore: shelfStore,
                    libraryStore: libraryStore,
                    syncStore: syncStore,
                    textExpansionCoordinator: textExpansionCoordinator,
                    permissionStore: permissionStore,
                    hotKeyStore: hotKeyStore,
                    automationStore: automationStore,
                    sensitiveVault: sensitiveVault
                )
            }
        }
        .task { libraryStore.start() }
        .onDisappear { libraryStore.stop() }
        .onChange(of: focusedFeatureID) { selectedMode = nil }
        .onChange(of: settingsStore.settings.clipboard) {
            libraryStore.settingsDidChange()
        }
    }
}

private enum ClipboardWorkspaceMode: String, CaseIterable, Identifiable {
    case library
    case settings
    var id: String { rawValue }
}
