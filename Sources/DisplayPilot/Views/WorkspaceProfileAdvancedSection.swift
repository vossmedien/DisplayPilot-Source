import SwiftUI

extension WorkspaceProfileSettingsSection {
    func advancedEditor(_ profile: WorkspaceProfile) -> some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Picker(
                        L10n.string("workspace.kind", "Typ"),
                        selection: Binding(
                            get: { profile.deviceKind },
                            set: { newValue in
                                workspaceProfileStore.updateSelectedProfile {
                                    $0.deviceKind = newValue
                                    $0.systemImage = newValue.defaultSymbolName
                                }
                            }
                        )
                    ) {
                        ForEach(WorkspaceProfileDeviceKind.allCases) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }

                    Picker(
                        L10n.string("workspace.icon", "Icon"),
                        selection: Binding(
                            get: { profile.systemImage },
                            set: { newValue in workspaceProfileStore.updateSelectedProfile { $0.systemImage = newValue } }
                        )
                    ) {
                        ForEach(profileSymbols, id: \.self) { symbolName in
                            Label(profileSymbolTitle(symbolName), systemImage: symbolName).tag(symbolName)
                        }
                    }
                }

                DisclosureGroup(L10n.string("workspace.scene.diagnostics", "Technische Diagnose")) {
                    Text(rawMappingSummary(for: profile))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                WorkspaceSceneSettingsEditor(
                    profileStore: workspaceProfileStore,
                    profile: profile,
                    menuBarConfiguration: menuBarControlStore.configuration,
                    clipboardRules: settingsStore.settings.clipboard.appRules,
                    panelService: panelService
                )

                HStack(spacing: 8) {
                    Button {
                        workspaceProfileStore.duplicateSelectedProfile()
                    } label: {
                        Label(L10n.string("workspace.duplicate", "Duplizieren"), systemImage: "plus.square.on.square")
                    }
                    .buttonStyle(.glass)

                    Button(role: .destructive) {
                        workspaceProfileStore.removeSelectedProfile()
                    } label: {
                        Label(L10n.string("workspace.remove", "Entfernen"), systemImage: "trash")
                    }
                    .buttonStyle(.glass)
                    .disabled(profile.isProtected || workspaceProfileStore.profiles.count <= 1)

                    Spacer()

                    Button {
                        importProfiles()
                    } label: {
                        Label(L10n.string("workspace.import", "Import"), systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(.glass)

                    Button {
                        exportProfiles()
                    } label: {
                        Label(L10n.string("workspace.export", "Export"), systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.glass)
                }
            }
            .padding(.top, 8)
        } label: {
            Label(L10n.string("workspace.builder.advanced", "Erweitert"), systemImage: "slider.horizontal.3")
                .font(.subheadline.weight(.semibold))
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    var profileSymbols: [String] {
        [
            "macbook",
            "laptopcomputer",
            "desktopcomputer",
            "macmini",
            "gamecontroller",
            "appletv",
            "sparkles.tv",
            "rectangle.connected.to.line.below"
        ]
    }

    func profileSymbolTitle(_ symbolName: String) -> String {
        switch symbolName {
        case "macbook": L10n.string("workspace.symbol.macBook", "MacBook")
        case "laptopcomputer": L10n.string("workspace.symbol.laptop", "Laptop")
        case "desktopcomputer": L10n.string("workspace.symbol.desktop", "Desktop")
        case "macmini": L10n.string("workspace.symbol.macMini", "Mac mini")
        case "gamecontroller": L10n.string("workspace.symbol.gaming", "Gaming")
        case "appletv": L10n.string("workspace.symbol.tv", "TV")
        case "sparkles.tv": L10n.string("workspace.symbol.entertainment", "Entertainment")
        case "rectangle.connected.to.line.below": L10n.string("workspace.symbol.dock", "Dock-Arbeitsplatz")
        default: L10n.string("workspace.symbol.workspace", "Workspace")
        }
    }

    func rawMappingSummary(for profile: WorkspaceProfile) -> String {
        [
            "displayPresetID=\(profile.displayPresetID ?? "nil")",
            "inputRouteProfileID=\(profile.inputRouteProfileID ?? "nil")",
            "brightness=\(profile.brightnessByDisplayID.count)",
            "scaling=\(profile.scalingOptionIDByDisplayID.count)",
            "power=\(profile.powerStateByDisplayID.count)",
            "windowLayoutSnapshotID=\(profile.windowLayoutSnapshotID ?? "nil")",
            "automationRules=\(profile.automationRuleIDs.count)"
        ].joined(separator: "\n")
    }

    func exportProfiles() {
        guard let url = panelService.exportURL() else {
            return
        }

        workspaceProfileStore.exportProfiles(to: url)
    }

    func importProfiles() {
        guard let url = panelService.importURL() else {
            return
        }

        workspaceProfileStore.importProfiles(from: url)
    }
}
