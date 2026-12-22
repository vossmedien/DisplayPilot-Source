import Foundation

@MainActor
enum DisplayPilotCommandCatalog {
    static func commands(runtime: DisplayPilotActionRuntime = .shared) -> [DisplayPilotCommand] {
        (builtInCommands + additionalSettingsCommands + dynamicCommands(runtime: runtime)).map { value in
            var command = value
            command.availability = runtime.availability(for: command.request)
            return command
        }
    }

    private static var additionalSettingsCommands: [DisplayPilotCommand] {
        let existing: Set<SettingsSection> = [.general, .windows, .clipboard, .permissions]
        return SettingsSection.allCases.filter { !existing.contains($0) }.map { section in
            DisplayPilotCommand(
                id: "settings.\(section.rawValue)",
                title: L10n.format("commandPalette.settings.open", "%@ öffnen", section.title),
                subtitle: section.subtitle,
                systemImage: section.systemImage,
                group: .settings,
                keywords: ["settings", "preferences", section.rawValue],
                request: .openSettings(section),
                confirmationMessage: nil
            )
        }
    }

    private static let builtInCommands: [DisplayPilotCommand] = [
        command("projects.new", "Neues Projekt", "Vorlage, Dateien und Workspace-Szene verbinden", "folder.badge.plus", .workspaces, ["project", "projekt", "template", "vorlage"], .showProjectWorkflow),
        command("projects.assets", "Dateien ablegen", "Bilder und Dateien mit einem Exportrezept speichern", "tray.and.arrow.down", .workspaces, ["export", "drop", "ablegen", "webbild", "dateien"], .showProjectAssets),
        command("privacy.toggle", "Präsentationsmodus umschalten", "Privacy Guard für Bildschirmfreigaben", "shield.lefthalf.filled", .privacy, ["schutz", "presentation", "screen share"], .togglePresentationMode),
        command("windows.switcher", "Fensterwechsler öffnen", "Fenster suchen und fokussieren", "macwindow.on.rectangle", .windows, ["window", "switch"], .showWindowSwitcher),
        command("clipboard.shelf", "Zwischenablage öffnen", "Clipboard-Shelf anzeigen", "list.clipboard", .clipboard, ["clipboard", "verlauf"], .showClipboardShelf),
        command("clipboard.smartPaste", "Smart Paste", "Inhalt passend zur Ziel-App sicher umformen", "text.badge.checkmark", .clipboard, ["clipboard", "transformieren", "paste"], .showSmartPaste(format: .automatic)),
        command("clipboard.cleanURL", "URL bereinigen", "Trackingparameter lokal prüfen, Vorschau und Undo", "link.badge.plus", .clipboard, ["clipboard", "clean url", "tracking", "utm"], .showCleanURL),
        command("quickPanel.show", "Quick Panel öffnen", "Angeheftete Commands kompakt ausführen", "square.grid.2x2", .suggested, ["favorites", "favoriten", "pinned"], .showQuickPanel),
        command("workspace.undo", "Workspace rückgängig machen", nil, "arrow.uturn.backward", .workspaces, ["rollback", "undo"], .undoWorkspace),
        command("windows.left", "Fenster links anordnen", nil, "rectangle.leadinghalf.inset.filled", .windows, ["snap", "hälfte"], .snapFocusedWindow(.leftHalf)),
        command("windows.right", "Fenster rechts anordnen", nil, "rectangle.trailinghalf.inset.filled", .windows, ["snap", "hälfte"], .snapFocusedWindow(.rightHalf)),
        command("windows.maximize", "Fenster maximieren", nil, "arrow.up.left.and.arrow.down.right.square", .windows, ["snap", "groß"], .snapFocusedWindow(.maximize)),
        command("alwaysAwake.start", "Mac wach halten", nil, "cup.and.heat.waves", .displays, ["caffeinate", "sleep"], .setAlwaysAwake(true)),
        command("alwaysAwake.stop", "Wachhalten beenden", nil, "moon.zzz", .displays, ["caffeinate", "sleep"], .setAlwaysAwake(false)),
        command("extension.color", "Farbe aufnehmen", nil, "eyedropper", .suggested, ["pipette", "color"], .runExtension(extensionID: .colorSampler, commandID: .pickColor)),
        command("extension.screenText", "Bildschirmtext erfassen", nil, "text.viewfinder", .suggested, ["ocr", "capture"], .runExtension(extensionID: .screenTextCapture, commandID: .captureText)),
        command("extension.screenshot", "Screenshot aufnehmen", nil, "rectangle.dashed", .suggested, ["screenshot", "clipper", "capture", "fenster", "display", "scrolling"], .runExtension(extensionID: .screenshotClipper, commandID: .captureScreenshot)),
        command("clipboard.pause", "Zwischenablage-Aufnahme pausieren", nil, "pause.circle", .clipboard, ["capture", "privacy"], .setClipboardCapturePaused(true)),
        command("clipboard.resume", "Zwischenablage-Aufnahme fortsetzen", nil, "play.circle", .clipboard, ["capture"], .setClipboardCapturePaused(false)),
        command("audio.switchOutput", "Tonausgabe wechseln", nil, "speaker.wave.2", .suggested, ["audio", "ton", "lautsprecher", "kopfhörer", "output"], .switchAudioOutput),
        command("audio.microphoneMute", "Mikrofon stumm oder an", nil, "mic.slash", .suggested, ["audio", "mic", "mute", "stumm"], .toggleMicrophoneMute),
        command("settings.general", "Allgemeine Einstellungen öffnen", nil, "gearshape", .settings, ["preferences"], .openSettings(.general)),
        command("settings.windows", "Fenster-Einstellungen öffnen", nil, "macwindow", .settings, ["preferences", "snap"], .openSettings(.windows)),
        command("settings.clipboard", "Zwischenablage-Einstellungen öffnen", nil, "list.clipboard", .settings, ["preferences"], .openSettings(.clipboard)),
        command("settings.permissions", "Datenschutz & Berechtigungen öffnen", nil, "hand.raised", .settings, ["privacy", "permission"], .openSettings(.permissions))
    ]

    private static func dynamicCommands(runtime: DisplayPilotActionRuntime) -> [DisplayPilotCommand] {
        DisplayPilotActionEntitySnapshot.Kind.allCases.flatMap { kind in
            runtime.entities(kind: kind).map { dynamicCommand(for: $0) }
        }
    }

    private static func dynamicCommand(for entity: DisplayPilotActionEntitySnapshot) -> DisplayPilotCommand {
        let metadata: (String, DisplayPilotCommandGroup, DisplayPilotActionRequest, String?)
        switch entity.kind {
        case .workspace:
            metadata = ("workspace", .workspaces, .applyWorkspace(profileID: entity.id), confirmation(L10n.string("commandPalette.kind.workspace", "Workspace"), entity.title))
        case .displayPreset:
            metadata = ("display", .displays, .applyDisplayPreset(presetID: entity.id), confirmation(L10n.string("commandPalette.kind.displayPreset", "Display-Preset"), entity.title))
        case .windowLayout:
            metadata = ("layout", .windows, .restoreWindowLayout(snapshotID: entity.id), confirmation(L10n.string("commandPalette.kind.windowLayout", "Fensterlayout"), entity.title))
        case .window:
            metadata = ("window", .windows, .focusWindow(itemID: entity.id), nil)
        case .windowTab:
            let components = entity.id.split(separator: "|", maxSplits: 1).map(String.init)
            let request: DisplayPilotActionRequest = components.count == 2
                ? .selectWindowTab(groupID: components[0], memberID: components[1])
                : .openSettings(.windows)
            metadata = ("windowTab", .windows, request, nil)
        case .windowTabNavigation:
            let components = entity.id.split(separator: "|", maxSplits: 1).map(String.init)
            let offset = components.last == "previous" ? -1 : 1
            let request: DisplayPilotActionRequest = components.count == 2
                ? .selectRelativeWindowTab(groupID: components[0], offset: offset)
                : .openSettings(.windows)
            metadata = ("windowTabNavigation", .windows, request, nil)
        case .automation:
            metadata = ("automation", .automations, .runAutomation(ruleID: entity.id), confirmation(L10n.string("commandPalette.kind.automation", "Automation"), entity.title))
        case .inputProfile:
            metadata = ("input", .displays, .switchInput(profileID: entity.id), confirmation(L10n.string("commandPalette.kind.input", "Monitor-Input"), entity.title))
        case .clipboardCollection:
            metadata = ("collection", .clipboard, .openClipboardCollection(collectionID: entity.id), nil)
        case .clipboardSnippet:
            metadata = ("snippet", .clipboard, .copyClipboardSnippet(snippetID: entity.id), nil)
        case .extensionCommand:
            let components = entity.id.split(separator: "|", maxSplits: 1).map(String.init)
            let request: DisplayPilotActionRequest = components.count == 2
                ? .runExtension(
                    extensionID: DisplayPilotExtensionID(rawValue: components[0]),
                    commandID: ExtensionCommandID(rawValue: components[1])
                )
                : .openSettings(.extensions)
            metadata = ("extension", .suggested, request, nil)
        }
        return DisplayPilotCommand(
            id: "\(metadata.0).\(entity.id)",
            title: entity.title,
            subtitle: entity.subtitle,
            systemImage: entity.systemImage,
            group: metadata.1,
            keywords: [metadata.0],
            request: metadata.2,
            confirmationMessage: metadata.3
        )
    }

    private static func command(
        _ id: String, _ title: String, _ subtitle: String?, _ image: String,
        _ group: DisplayPilotCommandGroup, _ keywords: [String], _ request: DisplayPilotActionRequest
    ) -> DisplayPilotCommand {
        DisplayPilotCommand(
            id: id,
            title: L10n.string("commandPalette.\(id).title", title),
            subtitle: subtitle.map { L10n.string("commandPalette.\(id).subtitle", $0) },
            systemImage: image,
            group: group,
            keywords: keywords,
            request: request,
            confirmationMessage: nil
        )
    }

    private static func confirmation(_ kind: String, _ name: String) -> String {
        L10n.format("commandPalette.confirm.apply", "%@ „%@“ jetzt anwenden?", kind, name)
    }
}
