import Foundation

extension AutomationRule {
    static func defaultRules() -> [AutomationRule] {
        [
            AutomationRule(
                id: "automation-workspace-local-when-all-displays",
                name: L10n.string("automation.default.workspaceAllDisplays", "Arbeitsplatz 1 bei allen Displays"),
                isEnabled: false,
                trigger: .displaySetChanged,
                conditions: [.workspaceScope(.all)],
                actions: [.applyWorkspaceProfile(profileID: "workspace-local")],
                debounceMilliseconds: 1_200
            ),
            AutomationRule(
                id: "automation-enable-cursor-brightness",
                name: L10n.string("automation.default.cursorBrightness", "Cursor steuert Helligkeit und TV/Monitor-Lautstärke"),
                isEnabled: false,
                trigger: .cursorDisplayChanged,
                actions: [.setFocusedBrightnessKeys(true), .setFocusedVolumeKeys(true)],
                debounceMilliseconds: 1_000
            )
        ]
    }

    static func workspaceAutomationTemplates(
        profileID: String = "workspace-local",
        profileName: String? = nil,
        includesGeneralTemplates: Bool = true
    ) -> [AutomationRule] {
        let trimmedProfileName = profileName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let resolvedProfileName = trimmedProfileName.isEmpty
            ? L10n.string("workspace.default.local", "Arbeitsplatz 1")
            : trimmedProfileName
        let usesDefaultProfile = profileID == "workspace-local"
        let displaySetTemplateID = usesDefaultProfile
            ? "automation-workspace-local-when-all-displays"
            : "automation-workspace-\(profileID)-when-display-set"
        let wakeTemplateID = usesDefaultProfile
            ? "automation-workspace-local-on-wake"
            : "automation-workspace-\(profileID)-on-wake"
        var templates = [
            AutomationRule(
                id: displaySetTemplateID,
                name: usesDefaultProfile
                    ? L10n.string("automation.default.workspaceAllDisplays", "Arbeitsplatz 1 bei allen Displays")
                    : L10n.format("automation.template.workspaceAllDisplays.named", "%@ bei allen Displays", resolvedProfileName),
                isEnabled: false,
                trigger: .displaySetChanged,
                conditions: [.workspaceScope(.all)],
                actions: [.applyWorkspaceProfile(profileID: profileID)],
                debounceMilliseconds: 1_200
            ),
            AutomationRule(
                id: wakeTemplateID,
                name: usesDefaultProfile
                    ? L10n.string("automation.template.workspaceWake", "Arbeitsplatz 1 nach Wake/Unlock")
                    : L10n.format("automation.template.workspaceWake.named", "%@ nach Wake/Unlock", resolvedProfileName),
                isEnabled: false,
                trigger: .wakeOrUnlock,
                conditions: [.workspaceScope(.all)],
                actions: [.applyWorkspaceProfile(profileID: profileID)],
                debounceMilliseconds: 1_500
            )
        ]

        guard includesGeneralTemplates else {
            return templates
        }

        templates.append(contentsOf: [
            AutomationRule(
                id: "automation-enable-cursor-brightness",
                name: L10n.string("automation.default.cursorBrightness", "Cursor steuert Helligkeit und TV/Monitor-Lautstärke"),
                isEnabled: false,
                trigger: .cursorDisplayChanged,
                actions: [.setFocusedBrightnessKeys(true), .setFocusedVolumeKeys(true)],
                debounceMilliseconds: 1_000
            ),
            AutomationRule(
                id: "automation-open-display-settings-built-in-only",
                name: L10n.string("automation.template.openDisplaySettingsBuiltInOnly", "Display-Einstellungen bei nur MacBook"),
                isEnabled: false,
                trigger: .displaySetChanged,
                conditions: [.workspaceScope(.builtInOnly)],
                actions: [.openDisplaySettings],
                debounceMilliseconds: 1_200
            ),
            AutomationRule(
                id: "automation-read-inputs-on-wake",
                name: L10n.string("automation.template.readInputsOnWake", "Inputs nach Wake/Unlock lesen"),
                isEnabled: false,
                trigger: .wakeOrUnlock,
                actions: [.readCurrentInputs],
                debounceMilliseconds: 1_500
            )
        ])
        return templates
    }

    static func windowSnapShortcutTemplates() -> [AutomationRule] {
        [
            windowSnapShortcutTemplate(id: "automation-window-snap-left-half", action: .leftHalf, shortcut: .windowSnapLeftHalf),
            windowSnapShortcutTemplate(id: "automation-window-snap-right-half", action: .rightHalf, shortcut: .windowSnapRightHalf),
            windowSnapShortcutTemplate(id: "automation-window-snap-top-half", action: .topHalf, shortcut: .windowSnapTopHalf),
            windowSnapShortcutTemplate(id: "automation-window-snap-bottom-half", action: .bottomHalf, shortcut: .windowSnapBottomHalf),
            windowSnapShortcutTemplate(id: "automation-window-snap-top-left-quarter", action: .topLeftQuarter, shortcut: .windowSnapTopLeftQuarter),
            windowSnapShortcutTemplate(id: "automation-window-snap-top-right-quarter", action: .topRightQuarter, shortcut: .windowSnapTopRightQuarter),
            windowSnapShortcutTemplate(id: "automation-window-snap-bottom-left-quarter", action: .bottomLeftQuarter, shortcut: .windowSnapBottomLeftQuarter),
            windowSnapShortcutTemplate(id: "automation-window-snap-bottom-right-quarter", action: .bottomRightQuarter, shortcut: .windowSnapBottomRightQuarter),
            windowSnapShortcutTemplate(id: "automation-window-snap-left-third", action: .leftThird, shortcut: .windowSnapLeftThird),
            windowSnapShortcutTemplate(id: "automation-window-snap-center-third", action: .centerThird, shortcut: .windowSnapCenterThird),
            windowSnapShortcutTemplate(id: "automation-window-snap-right-third", action: .rightThird, shortcut: .windowSnapRightThird),
            windowSnapShortcutTemplate(id: "automation-window-snap-left-two-thirds", action: .leftTwoThirds, shortcut: .windowSnapLeftTwoThirds),
            windowSnapShortcutTemplate(id: "automation-window-snap-right-two-thirds", action: .rightTwoThirds, shortcut: .windowSnapRightTwoThirds),
            windowSnapShortcutTemplate(id: "automation-window-snap-top-third", action: .topThird, shortcut: .windowSnapTopThird),
            windowSnapShortcutTemplate(id: "automation-window-snap-middle-third", action: .middleThird, shortcut: .windowSnapMiddleThird),
            windowSnapShortcutTemplate(id: "automation-window-snap-bottom-third", action: .bottomThird, shortcut: .windowSnapBottomThird),
            windowSnapShortcutTemplate(id: "automation-window-snap-top-two-thirds", action: .topTwoThirds, shortcut: .windowSnapTopTwoThirds),
            windowSnapShortcutTemplate(id: "automation-window-snap-bottom-two-thirds", action: .bottomTwoThirds, shortcut: .windowSnapBottomTwoThirds),
            windowSnapShortcutTemplate(id: "automation-window-snap-center", action: .center, shortcut: .windowSnapCenter),
            windowSnapShortcutTemplate(id: "automation-window-snap-grow", action: .grow, shortcut: .windowSnapGrow),
            windowSnapShortcutTemplate(id: "automation-window-snap-shrink", action: .shrink, shortcut: .windowSnapShrink),
            windowSnapShortcutTemplate(id: "automation-window-snap-maximize", action: .maximize, shortcut: .windowSnapMaximize),
            windowSnapShortcutTemplate(id: "automation-window-snap-almost-maximize", action: .almostMaximize, shortcut: .windowSnapAlmostMaximize),
            windowSnapShortcutTemplate(id: "automation-window-snap-maximize-width", action: .maximizeWidth, shortcut: .windowSnapMaximizeWidth),
            windowSnapShortcutTemplate(id: "automation-window-snap-maximize-height", action: .maximizeHeight, shortcut: .windowSnapMaximizeHeight),
            windowSnapShortcutTemplate(id: "automation-window-snap-next-display", action: .nextDisplay, shortcut: .windowSnapNextDisplay),
            windowSnapShortcutTemplate(id: "automation-window-snap-previous-display", action: .previousDisplay, shortcut: .windowSnapPreviousDisplay),
            AutomationRule(
                id: "automation-window-undo-last-change",
                name: L10n.string("automation.template.windowUndoLastChange", "Fenster: letzte Änderung rückgängig"),
                isEnabled: false,
                trigger: .shortcut(.windowUndoLastChange),
                actions: [.undoLastWindowChange],
                debounceMilliseconds: 250
            ),
            windowSnapShortcutTemplate(id: "automation-window-snap-cycle-halves", action: .cycleHalves, shortcut: .windowSnapCycleHalves),
            windowSnapShortcutTemplate(id: "automation-window-snap-cycle-thirds", action: .cycleThirds, shortcut: .windowSnapCycleThirds),
            windowSnapShortcutTemplate(id: "automation-window-snap-cycle-vertical-thirds", action: .cycleVerticalThirds, shortcut: .windowSnapCycleVerticalThirds),
            windowSnapShortcutTemplate(id: "automation-window-snap-cycle-two-thirds", action: .cycleTwoThirds, shortcut: .windowSnapCycleTwoThirds),
            windowSnapShortcutTemplate(id: "automation-window-snap-cycle-quarters", action: .cycleQuarters, shortcut: .windowSnapCycleQuarters)
        ]
    }

    static func windowFocusAutomationTemplates() -> [AutomationRule] {
        [
            AutomationRule(
                id: "automation-window-focus-center",
                name: L10n.string("automation.template.windowFocus.center", "Fenster-Fokus: zentrieren"),
                isEnabled: false,
                trigger: .windowFocused(bundleIdentifier: nil),
                actions: [.snapFocusedWindow(.center)],
                debounceMilliseconds: 500
            ),
            AutomationRule(
                id: "automation-window-focus-almost-maximize",
                name: L10n.string("automation.template.windowFocus.almostMaximize", "Fenster-Fokus: Arbeitsfläche nutzen"),
                isEnabled: false,
                trigger: .windowFocused(bundleIdentifier: nil),
                actions: [.snapFocusedWindow(.almostMaximize)],
                debounceMilliseconds: 500
            )
        ]
    }

    static func windowSnapPresetShortcutTemplate(
        preset: WindowSnapPreset,
        shortcut: AppHotKey
    ) -> AutomationRule {
        AutomationRule(
            id: "automation-window-snap-preset-\(preset.id)",
            name: L10n.format("automation.template.windowSnapPreset.name", "Fensterposition: %@", preset.displayName),
            isEnabled: false,
            trigger: .shortcut(shortcut),
            actions: [.applyWindowSnapPreset(presetID: preset.id)],
            debounceMilliseconds: 250
        )
    }

    static func windowLayoutRestoreShortcutTemplate(
        snapshot: WindowLayoutSnapshot,
        shortcut: AppHotKey
    ) -> AutomationRule {
        AutomationRule(
            id: "automation-window-layout-\(snapshot.id)",
            name: L10n.format("automation.template.windowLayout.name", "Fensterlayout: %@", snapshot.name),
            isEnabled: false,
            trigger: .shortcut(shortcut),
            actions: [.restoreWindowLayout(snapshotID: snapshot.id)],
            debounceMilliseconds: 250
        )
    }

    private static func windowSnapShortcutTemplate(
        id: String,
        action: WindowSnapAction,
        shortcut: AppHotKey
    ) -> AutomationRule {
        AutomationRule(
            id: id,
            name: L10n.format("automation.template.windowSnap.name", "Fenster: %@", action.title),
            isEnabled: false,
            trigger: .shortcut(shortcut),
            actions: [.snapFocusedWindow(action)],
            debounceMilliseconds: 250
        )
    }
}
