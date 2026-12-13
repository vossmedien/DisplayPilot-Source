import Foundation

struct WorkspaceBuilderGroupNotice: Equatable, Sendable {
    enum Tone: String, Equatable, Sendable {
        case info
        case warning
        case experimental
    }

    let title: String
    let detail: String
    let tone: Tone

    static func resolve(
        for group: WorkspaceBuilderGroup,
        context: WorkspaceBuilderGroupNoticeContext
    ) -> WorkspaceBuilderGroupNotice? {
        switch group {
        case .displays:
            return displaysNotice(context)
        case .inputs:
            return inputsNotice(context)
        case .scaling:
            return scalingNotice(context)
        case .brightness:
            return brightnessNotice(context)
        case .power:
            return powerNotice(context)
        case .windows:
            return windowsNotice(context)
        case .windowSwitcher:
            return windowSwitcherNotice(context)
        case .alwaysAwake:
            return nil
        case .automation:
            return automationNotice(context)
        }
    }

    private static func displaysNotice(_ context: WorkspaceBuilderGroupNoticeContext) -> WorkspaceBuilderGroupNotice? {
        guard !context.hasExternalDisplays else {
            return nil
        }

        return WorkspaceBuilderGroupNotice(
            title: L10n.string("workspace.builder.notice.displaysBuiltIn.title", "Nur das MacBook-Display verbunden"),
            detail: L10n.string(
                "workspace.builder.notice.displaysBuiltIn.detail",
                "Display-Layouts mit externen Monitoren erscheinen automatisch, sobald diese verbunden sind."
            ),
            tone: .info
        )
    }

    private static func inputsNotice(_ context: WorkspaceBuilderGroupNoticeContext) -> WorkspaceBuilderGroupNotice? {
        guard context.hasInputRoutes else {
            return WorkspaceBuilderGroupNotice(
                title: L10n.string("workspace.builder.notice.inputsNoProfiles.title", "Keine Input-Routen angelegt"),
                detail: L10n.string(
                    "workspace.builder.notice.inputsNoProfiles.detail",
                    "Lege zuerst ein Geräteprofil an, damit DisplayPilot Monitore gesammelt umschalten kann."
                ),
                tone: .warning
            )
        }

        guard context.hasConnectedInputDisplays else {
            return WorkspaceBuilderGroupNotice(
                title: L10n.string("workspace.builder.notice.inputsNoDisplays.title", "Keine inputfähigen Monitore verbunden"),
                detail: L10n.string(
                    "workspace.builder.notice.inputsNoDisplays.detail",
                    "Input-Routing wird angewendet, sobald ein unterstützter externer Monitor verbunden ist."
                ),
                tone: .info
            )
        }

        return nil
    }

    private static func scalingNotice(_ context: WorkspaceBuilderGroupNoticeContext) -> WorkspaceBuilderGroupNotice? {
        guard context.hasDisplays else {
            return noDisplaysNotice(detailKey: "workspace.builder.notice.noDisplays.detail")
        }

        guard context.hasScalingOptions else {
            return WorkspaceBuilderGroupNotice(
                title: L10n.string("workspace.builder.notice.scalingNoOptions.title", "Keine Skalierungsstufen geladen"),
                detail: L10n.string(
                    "workspace.builder.notice.scalingNoOptions.detail",
                    "Aktualisiere die Display-Erkennung, bevor du Skalierung in diesem Workspace speicherst."
                ),
                tone: .warning
            )
        }

        return nil
    }

    private static func brightnessNotice(_ context: WorkspaceBuilderGroupNoticeContext) -> WorkspaceBuilderGroupNotice? {
        guard !context.hasDisplays else {
            return nil
        }

        return noDisplaysNotice(detailKey: "workspace.builder.notice.brightnessNoDisplays.detail")
    }

    private static func powerNotice(_ context: WorkspaceBuilderGroupNoticeContext) -> WorkspaceBuilderGroupNotice? {
        guard context.hasExternalDisplays else {
            return WorkspaceBuilderGroupNotice(
                title: L10n.string("workspace.builder.notice.powerNoExternal.title", "Nur für externe Monitore"),
                detail: L10n.string(
                    "workspace.builder.notice.powerNoExternal.detail",
                    "Physisches Ein- und Ausschalten wird nur für erkannte externe Monitore angeboten."
                ),
                tone: .info
            )
        }

        return WorkspaceBuilderGroupNotice(
            title: L10n.string("workspace.builder.notice.powerExperimental.title", "Experimentelle Hardware-Steuerung"),
            detail: L10n.string(
                "workspace.builder.notice.powerExperimental.detail",
                "Ausschalten ist nicht bei jedem Monitor zuverlässig rückgängig zu machen. DisplayPilot wendet nur gespeicherte Zustände an."
            ),
            tone: .experimental
        )
    }

    private static func windowsNotice(_ context: WorkspaceBuilderGroupNoticeContext) -> WorkspaceBuilderGroupNotice? {
        guard context.hasAccessibilityPermission else {
            return WorkspaceBuilderGroupNotice(
                title: L10n.string("workspace.builder.notice.windowsPermission.title", "Bedienungshilfen fehlen"),
                detail: L10n.string(
                    "workspace.builder.notice.windowsPermission.detail",
                    "Fensterlayouts lassen sich erst zuverlässig speichern und wiederherstellen, wenn DisplayPilot diese Berechtigung hat."
                ),
                tone: .warning
            )
        }

        guard context.windowLayoutCount > 0 else {
            return WorkspaceBuilderGroupNotice(
                title: L10n.string("workspace.builder.notice.windowsNoSnapshots.title", "Noch kein Fensterlayout gespeichert"),
                detail: L10n.string(
                    "workspace.builder.notice.windowsNoSnapshots.detail",
                    "Übernimm den aktuellen Zustand, um die sichtbaren Fensterpositionen in diesem Workspace zu speichern."
                ),
                tone: .info
            )
        }

        return nil
    }

    private static func windowSwitcherNotice(_ context: WorkspaceBuilderGroupNoticeContext) -> WorkspaceBuilderGroupNotice? {
        guard context.hasScreenRecordingPermission else {
            return WorkspaceBuilderGroupNotice(
                title: L10n.string("workspace.builder.notice.switcherScreenRecording.title", "Bildschirmaufnahme fehlt"),
                detail: L10n.string(
                    "workspace.builder.notice.switcherScreenRecording.detail",
                    "Der Fensterwechsler funktioniert weiter, zeigt ohne diese Berechtigung aber App-Icons statt Live-Vorschauen."
                ),
                tone: .info
            )
        }

        return nil
    }

    private static func automationNotice(_ context: WorkspaceBuilderGroupNoticeContext) -> WorkspaceBuilderGroupNotice? {
        guard context.automationRuleCount == 0 else {
            return nil
        }

        return WorkspaceBuilderGroupNotice(
            title: L10n.string("workspace.builder.notice.automationNoRules.title", "Noch keine Automation verknüpft"),
            detail: L10n.string(
                "workspace.builder.notice.automationNoRules.detail",
                "Aktiviere diesen Bereich, um passende Automationsvorlagen für den Workspace anzulegen."
            ),
            tone: .info
        )
    }

    private static func noDisplaysNotice(detailKey: String) -> WorkspaceBuilderGroupNotice {
        WorkspaceBuilderGroupNotice(
            title: L10n.string("workspace.builder.notice.noDisplays.title", "Keine Displays geladen"),
            detail: L10n.string(
                detailKey,
                "Öffne die DisplayPilot-Menüleiste oder verbinde ein Display, damit aktuelle Werte geladen werden."
            ),
            tone: .warning
        )
    }
}

struct WorkspaceBuilderGroupNoticeContext: Equatable, Sendable {
    let hasDisplays: Bool
    let hasExternalDisplays: Bool
    let hasInputRoutes: Bool
    let hasConnectedInputDisplays: Bool
    let hasScalingOptions: Bool
    let hasAccessibilityPermission: Bool
    let hasScreenRecordingPermission: Bool
    let windowLayoutCount: Int
    let automationRuleCount: Int
}
