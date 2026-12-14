import SwiftUI

struct WindowLayoutSettingsSection: View {
    @ObservedObject var windowLayoutStore: WindowLayoutStore
    @ObservedObject var windowTabGroupStore: WindowTabGroupStore
    @ObservedObject var displayStore: DisplayStore
    @ObservedObject var automationStore: AutomationStore
    @ObservedObject var settingsStore: DisplayPilotSettingsStore
    let panelService = WindowLayoutPanelService()
    @Environment(\.settingsFeatureFocus) private var focusedFeatureID
    @State private var savedLayoutsExpanded: Bool?
    @State private var windowBehaviorExpanded: Bool?
    @State private var showsFocusedWindowTools = false

    private var showsWindowBehavior: Bool {
        windowBehaviorExpanded ?? focusedFeatureID.map(SettingsFeatureFocus.windowBehaviorIDs.contains) ?? false
    }

    private var showsSavedLayouts: Binding<Bool> {
        Binding(
            get: { savedLayoutsExpanded ?? (focusedFeatureID == .windowLayouts) },
            set: { savedLayoutsExpanded = $0 }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            Text(L10n.string(
                "windows.layout.settings.description",
                "Fensterlayouts speichern App-Fenster relativ zu Displays. Wenn ein Layout mit einer Monitor-Konstellation verknüpft ist, stellt DisplayPilot es nach dem Wiederanschließen automatisch wieder her."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            permissionWarning
            WindowTabGroupSettingsView(store: windowTabGroupStore, settings: windowManagementBinding)
                .id(DisplayPilotFeatureID.windowTabGroups.rawValue)

            WindowAppExceptionsView(options: windowManagementBinding.exceptions)
            WindowActivityView(automationStore: automationStore)

            DisclosureGroup(isExpanded: showsSavedLayouts) {
                VStack(alignment: .leading, spacing: 12) {
                    topologyBindingCard
                    HStack(alignment: .top, spacing: 12) {
                        snapshotList
                            .frame(width: 220)

                        Divider()

                        snapshotDetail
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                    }
                }
                .padding(.top, 8)
            } label: {
                Label(
                    L10n.string("windows.settings.savedLayouts", "Gespeicherte Layouts & Monitor-Automatik"),
                    systemImage: "rectangle.3.group"
                )
                .font(.subheadline.weight(.semibold))
            }

            .id(DisplayPilotFeatureID.windowLayouts.rawValue)

            Button {
                windowBehaviorExpanded = !showsWindowBehavior
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: showsWindowBehavior ? "chevron.down" : "chevron.right")
                        .font(.caption2.weight(.semibold))
                    Label(
                        L10n.string("windows.settings.behavior", "HUD, Gesten & Snap-Verhalten"),
                        systemImage: "cursorarrow.motionlines"
                    )
                    .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.string(
                "windows.settings.behavior",
                "HUD, Gesten & Snap-Verhalten"
            ))
            .accessibilityValue(showsWindowBehavior
                ? L10n.string("settings.group.expanded", "Aufgeklappt")
                : L10n.string("settings.group.collapsed", "Eingeklappt"))
            .accessibilityHint(L10n.string(
                "settings.group.toggle.hint",
                "Blendet die zugehörigen Einstellungen ein oder aus."
            ))
            .accessibilityIdentifier("window-snap-behavior-disclosure")

            if showsWindowBehavior {
                WindowSnapSettingsControls(settings: windowManagementBinding)
                    .padding(.top, 8)
            }

            DisclosureGroup(isExpanded: $showsFocusedWindowTools) {
                snapActions.padding(.top, 8)
            } label: {
                Label(
                    L10n.string("windows.settings.focusedTools", "Werkzeuge für das fokussierte Fenster"),
                    systemImage: "scope"
                )
                .font(.subheadline.weight(.semibold))
            }

            if let message = windowLayoutStore.lastMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let message = automationStore.lastMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let error = windowLayoutStore.lastError {
                StatusMessageView(message: error, style: .error)
            }

            if let error = automationStore.lastError {
                StatusMessageView(message: error, style: .error)
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onChange(of: focusedFeatureID) {
            savedLayoutsExpanded = nil
            windowBehaviorExpanded = nil
        }
        .onAppear {
            windowLayoutStore.refreshUndoState()
        }
    }

    private var windowManagementBinding: Binding<WindowManagementSettings> {
        Binding(
            get: { settingsStore.settings.windowManagement },
            set: { settingsStore.setWindowManagementSettings($0) }
        )
    }
}
