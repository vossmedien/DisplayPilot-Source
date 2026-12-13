import Foundation

extension AppDelegate {
    func actionEntities() -> [DisplayPilotActionEntitySnapshot] {
        let workspaces = isCoreFeatureEnabled(.workspaceAutopilot) ? workspaceProfileStore.profiles.map {
            DisplayPilotActionEntitySnapshot(
                id: $0.id,
                kind: .workspace,
                title: $0.name,
                subtitle: L10n.string("actions.kind.workspace", "Workspace"),
                systemImage: "rectangle.connected.to.line.below"
            )
        } : []
        let presets = isCoreFeatureEnabled(.displayControl) ? DisplayPreset.all.map {
            DisplayPilotActionEntitySnapshot(
                id: $0.id,
                kind: .displayPreset,
                title: $0.title,
                subtitle: L10n.string("actions.kind.display", "Display-Preset"),
                systemImage: "display.2"
            )
        } : []
        let layouts = isCoreFeatureEnabled(.windowLayouts) ? windowLayoutStore.snapshots.map {
            DisplayPilotActionEntitySnapshot(
                id: $0.id,
                kind: .windowLayout,
                title: $0.name,
                subtitle: L10n.string("actions.kind.windowLayout", "Fensterlayout"),
                systemImage: "rectangle.3.group"
            )
        } : []
        let automations = isCoreFeatureEnabled(.automation) ? automationStore.rules.map {
            DisplayPilotActionEntitySnapshot(
                id: $0.id,
                kind: .automation,
                title: $0.name,
                subtitle: L10n.string("actions.kind.automation", "Automation"),
                systemImage: "bolt.badge.automatic"
            )
        } : []
        let inputProfiles = isCoreFeatureEnabled(.inputProfiles) ? inputSwitchStore.routingProfiles.map {
            DisplayPilotActionEntitySnapshot(
                id: $0.id,
                kind: .inputProfile,
                title: $0.title(localDeviceName: inputSwitchStore.localDeviceName),
                subtitle: L10n.string("actions.kind.input", "Monitor-Input"),
                systemImage: $0.symbolName
            )
        } : []
        let collections = isCoreFeatureEnabled(.clipboardHistory) ? container.clipboardLibraryStore.collections.map {
            DisplayPilotActionEntitySnapshot(
                id: $0.id,
                kind: .clipboardCollection,
                title: $0.name,
                subtitle: L10n.string("actions.kind.clipboardCollection", "Clipboard-Sammlung"),
                systemImage: "folder"
            )
        } : []
        let snippets = isCoreFeatureEnabled(.clipboardHistory) ? container.clipboardLibraryStore.snippets.map {
            DisplayPilotActionEntitySnapshot(
                id: $0.id,
                kind: .clipboardSnippet,
                title: $0.name,
                subtitle: L10n.string("actions.kind.clipboardSnippet", "Snippet"),
                systemImage: "text.quote"
            )
        } : []
        let extensions: [DisplayPilotActionEntitySnapshot] = BuiltInExtensionCatalog.descriptors.flatMap {
            descriptor -> [DisplayPilotActionEntitySnapshot] in
            let featureDescriptor = DisplayPilotFeatureCatalog.featureDescriptor(for: descriptor)
            guard container.commercialStateStore.featureAccessState(for: featureDescriptor).isAllowed,
                  DisplayPilotFeatureCatalog.isEnabled(
                featureDescriptor,
                settings: container.settingsStore.settings
            ) else { return [] }
            return descriptor.commands.filter(\.exposesQuickAction).map { command in
                DisplayPilotActionEntitySnapshot(
                    id: "\(descriptor.id.rawValue)|\(command.id.rawValue)",
                    kind: .extensionCommand,
                    title: command.title,
                    subtitle: descriptor.title,
                    systemImage: command.systemImage
                )
            }
        }
        let windowTabs = isCoreFeatureEnabled(.windowTabGroups) ? container.windowTabGroupStore.groups.flatMap { group in
            group.members.map { member in
                DisplayPilotActionEntitySnapshot(
                    id: "\(group.id)|\(member.id)",
                    kind: .windowTab,
                    title: member.displayName,
                    subtitle: group.displayName,
                    systemImage: "rectangle.stack"
                )
            }
        } : []
        let windowTabNavigation = isCoreFeatureEnabled(.windowTabGroups) ? container.windowTabGroupStore.groups.flatMap { group in
            [
                DisplayPilotActionEntitySnapshot(
                    id: "\(group.id)|previous",
                    kind: .windowTabNavigation,
                    title: L10n.string("windows.tabGroups.previous", "Vorheriger Tab"),
                    subtitle: group.displayName,
                    systemImage: "chevron.left"
                ),
                DisplayPilotActionEntitySnapshot(
                    id: "\(group.id)|next",
                    kind: .windowTabNavigation,
                    title: L10n.string("windows.tabGroups.next", "Nächster Tab"),
                    subtitle: group.displayName,
                    systemImage: "chevron.right"
                )
            ]
        } : []
        let windows = isCoreFeatureEnabled(.windowSwitcher) ? actionWindowEntities() : []
        var result: [DisplayPilotActionEntitySnapshot] = []
        result.append(contentsOf: workspaces)
        result.append(contentsOf: presets)
        result.append(contentsOf: layouts)
        result.append(contentsOf: windows)
        result.append(contentsOf: windowTabs)
        result.append(contentsOf: windowTabNavigation)
        result.append(contentsOf: automations)
        result.append(contentsOf: inputProfiles)
        result.append(contentsOf: collections)
        result.append(contentsOf: snippets)
        result.append(contentsOf: extensions)
        return result
    }

    func prepareCommandEntities() {
        commandEntityPreparationTask?.cancel()
        guard isCoreFeatureEnabled(.commandPalette) else {
            commandEntityPreparationTask = nil
            return
        }
        commandEntityPreparationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await container.clipboardLibraryStore.prepareCommandMetadata()
            guard !Task.isCancelled else { return }
            container.commandPaletteStore.refresh()
            commandEntityPreparationTask = nil
        }
    }

    func cancelCommandEntityPreparation() {
        commandEntityPreparationTask?.cancel()
        commandEntityPreparationTask = nil
    }

    private func actionWindowEntities() -> [DisplayPilotActionEntitySnapshot] {
        let windowStore = container.windowSwitcherStore
        return windowStore.warmedItems.compactMap { item in
            guard windowStore.privacyDecision(for: item).protectionMode == nil else { return nil }
            return DisplayPilotActionEntitySnapshot(
                id: item.id,
                kind: .window,
                title: item.displayTitle,
                subtitle: item.appName,
                systemImage: "macwindow"
            )
        }
    }
}
