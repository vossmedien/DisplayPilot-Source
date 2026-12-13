import SwiftUI

extension WindowTabGroupSettingsView {
    var windowTabGroupDragActivationControls: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                Text(L10n.string(
                    "windows.tabGroups.dragActivation",
                    "Aktivierung beim Ziehen"
                ))
                Spacer()
                Picker(
                    L10n.string(
                        "windows.tabGroups.dragActivation.accessibility",
                        "Zusatztaste zum Stapeln beim Ziehen"
                    ),
                    selection: $settings.windowTabGroupDragActivationModifier
                ) {
                    ForEach(WindowTabGroupDragActivationModifier.allCases, id: \.rawValue) { modifier in
                        Text(windowTabGroupDragActivationTitle(for: modifier))
                            .tag(modifier)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(minWidth: 180)
                .accessibilityLabel(L10n.string(
                    "windows.tabGroups.dragActivation.accessibility",
                    "Zusatztaste zum Stapeln beim Ziehen"
                ))
                .accessibilityValue(windowTabGroupDragActivationTitle(
                    for: settings.windowTabGroupDragActivationModifier
                ))
                .accessibilityHint(windowTabGroupDragActivationHelp)
                .accessibilityIdentifier("window-tab-groups-drag-activation-modifier")
            }

            Text(windowTabGroupDragActivationHelp)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if settings.reservesCommandForWindowTabGroupDragging {
                Label(
                    L10n.string(
                        "windows.tabGroups.dragActivation.commandLockConflict",
                        "⌘ ist hier fürs Stapeln reserviert. Der ⌘-Startmonitor-Lock für Drag-to-Edge pausiert deshalb."
                    ),
                    systemImage: "info.circle"
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.leading, 2)
    }

    var windowTabGroupCreationHelp: String {
        guard settings.isWindowTabGroupDragMergeEnabled else {
            return L10n.string(
                "windows.tabGroups.creationHelp.disabled",
                "Beginne eine Gruppe im Fenster-HUD."
            )
        }
        let modifier = settings.windowTabGroupDragActivationModifier
        guard modifier != .none else {
            return L10n.string(
                "windows.tabGroups.creationHelp",
                "Ziehe ein Fenster kurz über eine fremde Titelleiste oder beginne eine Gruppe im Fenster-HUD."
            )
        }
        return L10n.format(
            "windows.tabGroups.creationHelp.modifier",
            "Halte %@ beim Ziehen über eine fremde Titelleiste oder beginne eine Gruppe im Fenster-HUD.",
            modifier.displaySymbol
        )
    }

    private var windowTabGroupDragActivationHelp: String {
        let modifier = settings.windowTabGroupDragActivationModifier
        guard modifier != .none else {
            return L10n.string(
                "windows.tabGroups.dragMerge.help",
                "Halte ein gezogenes Fenster kurz über der Titelleiste eines anderen Fensters und lasse es nach der Vorschau los."
            )
        }
        return L10n.format(
            "windows.tabGroups.dragActivation.help.modifier",
            "Halte %@ während des Ziehens gedrückt und lasse das Fenster erst nach der Stapelvorschau los.",
            modifier.displaySymbol
        )
    }

    private func windowTabGroupDragActivationTitle(
        for modifier: WindowTabGroupDragActivationModifier
    ) -> String {
        switch modifier {
        case .none:
            L10n.string("windows.tabGroups.dragActivation.none", "Ohne Zusatztaste")
        case .command:
            L10n.string("windows.tabGroups.dragActivation.command", "⌘ Befehlstaste")
        case .option:
            L10n.string("windows.tabGroups.dragActivation.option", "⌥ Wahltaste")
        case .shift:
            L10n.string("windows.tabGroups.dragActivation.shift", "⇧ Umschalttaste")
        case .control:
            L10n.string("windows.tabGroups.dragActivation.control", "⌃ Control-Taste")
        }
    }
}
