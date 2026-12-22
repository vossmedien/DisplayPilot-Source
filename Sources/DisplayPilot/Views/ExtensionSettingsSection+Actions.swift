import SwiftUI

extension ExtensionSettingsSection {
    func commandRows(
        descriptor: DisplayPilotExtensionDescriptor,
        state: DisplayPilotExtensionSettings
    ) -> some View {
        let rowLayout = featureCenterTextSize.usesStackedControls
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 10))
        return VStack(spacing: 8) {
            ForEach(descriptor.commands) { command in
                rowLayout {
                    Label(command.title, systemImage: command.systemImage)
                        .featureCenterFont(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    if !featureCenterTextSize.usesStackedControls { Spacer() }
                    HStack(spacing: 10) {
                    if let shortcut = state.shortcutsByCommandID[command.id.rawValue] ?? command.defaultShortcut {
                        HotKeyRecorder(shortcut: Binding(
                            get: {
                                settingsStore.settings.extensions
                                    .state(for: descriptor.id)
                                    .shortcutsByCommandID[command.id.rawValue] ?? shortcut
                            },
                            set: { shortcut in
                                store.setShortcut(
                                    shortcut,
                                    commandID: command.id,
                                    extensionID: descriptor.id
                                )
                            }
                        ))
                        .frame(
                            minWidth: 126 * featureCenterTextSize.scale,
                            minHeight: 28 * featureCenterTextSize.scale
                        )
                    }
                    if let conflict = shortcutConflict(
                        extensionID: descriptor.id,
                        commandID: command.id
                    ) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .help(L10n.format(
                                "extension.shortcut.conflict",
                                "Dieser Shortcut wird bereits von %@ verwendet.",
                                conflict.conflictingOwner
                            ))
                            .accessibilityLabel(L10n.format(
                                "extension.shortcut.conflict",
                                "Dieser Shortcut wird bereits von %@ verwendet.",
                                conflict.conflictingOwner
                            ))
                    }
                    Button {
                        store.execute(extensionID: descriptor.id, commandID: command.id, source: .settings)
                    } label: {
                        Image(systemName: store.executingExtensionIDs.contains(descriptor.id) ? "hourglass" : "play.fill")
                    }
                    .buttonStyle(.borderless)
                    .help(command.title)
                    .disabled(
                        store.executingExtensionIDs.contains(descriptor.id)
                            || store.runtimeStates[descriptor.id] != .active
                    )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    func shortcutConflict(
        extensionID: DisplayPilotExtensionID,
        commandID: ExtensionCommandID
    ) -> ExtensionShortcutConflict? {
        store.shortcutConflicts.first {
            $0.extensionID == extensionID && $0.commandID == commandID
        }
    }

    func enabledBinding(
        descriptor: DisplayPilotExtensionDescriptor
    ) -> Binding<Bool> {
        Binding(
            get: { settingsStore.settings.extensions.state(for: descriptor.id).isEnabled },
            set: { enabled in
                let state = settingsStore.settings.extensions.state(for: descriptor.id)
                if enabled, state.acceptedCapabilityDisclosureVersion != descriptor.schemaVersion {
                    pendingEnableID = descriptor.id
                } else {
                    store.setEnabled(enabled, extensionID: descriptor.id)
                }
            }
        )
    }

    var canConfirmPendingEnable: Bool {
        guard let id = pendingEnableID else { return false }
        return store.descriptors.contains { $0.id == id }
    }

    func confirmPendingEnable() {
        guard let id = pendingEnableID,
              let descriptor = store.descriptors.first(where: { $0.id == id })
        else {
            pendingEnableID = nil
            return
        }
        defer { pendingEnableID = nil }
        settingsStore.updateExtensionSettings(extensionID: id) {
            $0.acceptedCapabilityDisclosureVersion = descriptor.schemaVersion
            $0.isEnabled = true
        }
    }

    var capabilityDisclosure: String {
        guard let id = pendingEnableID,
              let descriptor = store.descriptors.first(where: { $0.id == id })
        else { return "" }
        return ExtensionCapabilityDisclosure.text(for: descriptor)
    }
}
