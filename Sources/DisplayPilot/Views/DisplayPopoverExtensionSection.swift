import SwiftUI

enum DisplayPopoverExtensionPresentation {
    static func showsSection(hasQuickActions: Bool, finderCutPasteAvailable: Bool) -> Bool {
        hasQuickActions || finderCutPasteAvailable
    }

    static func showsFinderCutPasteCancel(
        isEnabled: Bool,
        runtimeState: DisplayPilotExtensionRuntimeState,
        isArmed: Bool
    ) -> Bool {
        isEnabled && runtimeState == .active && isArmed
    }
}

extension DisplayPopoverView {
    struct ExtensionQuickAction: Identifiable {
        let extensionID: DisplayPilotExtensionID
        let command: DisplayPilotExtensionCommandDescriptor
        let shortcut: AppHotKey?

        var id: String { "\(extensionID.rawValue).\(command.id.rawValue)" }
    }

    var extensionQuickActions: [ExtensionQuickAction] {
        extensionPlatformStore.descriptors.flatMap { descriptor -> [ExtensionQuickAction] in
            let state = settingsStore.settings.extensions.state(for: descriptor.id)
            guard state.isEnabled else { return [] }
            return descriptor.commands.compactMap { command in
                guard state.quickActionCommandIDs.contains(command.id.rawValue) else { return nil }
                return ExtensionQuickAction(
                    extensionID: descriptor.id,
                    command: command,
                    shortcut: state.shortcutsByCommandID[command.id.rawValue]
                )
            }
        }
    }

    var finderCutPasteDescriptor: DisplayPilotExtensionDescriptor? {
        extensionPlatformStore.descriptors.first { $0.id == .finderCutPaste }
    }

    var showsExtensionSection: Bool {
        DisplayPopoverExtensionPresentation.showsSection(
            hasQuickActions: !extensionQuickActions.isEmpty,
            finderCutPasteAvailable: finderCutPasteDescriptor != nil
        )
    }

    var showsFinderCutPasteCancel: Bool {
        DisplayPopoverExtensionPresentation.showsFinderCutPasteCancel(
            isEnabled: settingsStore.settings.extensions.state(for: .finderCutPaste).isEnabled,
            runtimeState: extensionPlatformStore.runtimeStates[.finderCutPaste] ?? .inactive,
            isArmed: extensionPlatformStore.finderCutPasteIsArmed
        )
    }

    var extensionQuickActionSection: some View {
        VStack(spacing: 7) {
            if let descriptor = finderCutPasteDescriptor {
                finderCutPastePopoverItem(descriptor)
                if !extensionQuickActions.isEmpty {
                    Divider()
                }
            }
            ForEach(extensionQuickActions) { action in
                Button {
                    extensionPlatformStore.execute(
                        extensionID: action.extensionID,
                        commandID: action.command.id,
                        source: .menuBar
                    )
                } label: {
                    HStack(spacing: 9) {
                        Image(systemName: action.command.systemImage)
                            .frame(width: 18)
                        Text(action.command.title)
                            .lineLimit(1)
                        Spacer()
                        if let shortcut = action.shortcut {
                            Text(shortcut.displayTitle)
                                .font(.caption2.monospaced().weight(.semibold))
                                .foregroundStyle(.secondary)
                                .fixedSize()
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(
                    extensionPlatformStore.runtimeStates[action.extensionID] != .active ||
                    extensionPlatformStore.executingExtensionIDs.contains(action.extensionID)
                )
                .help(action.command.title)
            }
        }
    }

    private func finderCutPastePopoverItem(
        _ descriptor: DisplayPilotExtensionDescriptor
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 9) {
                Image(systemName: descriptor.systemImage)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(descriptor.title)
                        .lineLimit(1)
                    Text(
                        extensionPlatformStore.finderCutPasteIsArmed
                            ? L10n.string(
                                "popover.extensions.finderCutPaste.armed",
                                "Ausschneiden vorgemerkt"
                            )
                            : L10n.string(
                                "popover.extensions.finderCutPaste.detail",
                                "⌘X und ⌘V im Finder"
                            )
                    )
                    .font(.caption2)
                    .foregroundStyle(
                        extensionPlatformStore.finderCutPasteIsArmed ? .orange : .secondary
                    )
                }
                Spacer()
                ExtensionRuntimeBadge(
                    state: extensionPlatformStore.runtimeStates[descriptor.id] ?? .inactive
                )
                Button {
                    onOpenExtensionSettings()
                } label: {
                    Image(systemName: "gearshape")
                }
                .buttonStyle(.plain)
                .help(
                    L10n.string(
                        "popover.extensions.finderCutPaste.openSettings",
                        "Erweiterungseinstellungen öffnen"
                    )
                )
                .accessibilityLabel(
                    L10n.string(
                        "popover.extensions.finderCutPaste.openSettings",
                        "Erweiterungseinstellungen öffnen"
                    )
                )
            }

            if showsFinderCutPasteCancel {
                Button {
                    extensionPlatformStore.execute(
                        extensionID: .finderCutPaste,
                        commandID: .cancelFinderCutPaste,
                        source: .menuBar
                    )
                } label: {
                    Label(
                        L10n.string(
                            "extension.finderCutPaste.command.cancel",
                            "Ausschneiden abbrechen"
                        ),
                        systemImage: "xmark.circle"
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .disabled(extensionPlatformStore.executingExtensionIDs.contains(.finderCutPaste))
            }
        }
    }
}
