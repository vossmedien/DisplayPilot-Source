import Foundation

extension WorkspaceSetupReadinessSummary {
    static func inputRoutingItem(
        externalDisplayCount: Int,
        externalCompatibility: [DiagnosticsDisplayCompatibility],
        inputDeviceCount: Int
    ) -> WorkspaceSetupReadinessItem {
        if externalDisplayCount == 0 {
            return WorkspaceSetupReadinessItem(
                id: "input-routing",
                title: L10n.string("workspace.setup.readiness.inputs.title", "Input-Routing"),
                detail: L10n.string("workspace.setup.readiness.inputs.noExternal", "Input-Routing wird relevant, sobald externe Monitore verbunden sind."),
                state: .info,
                systemImage: "cable.connector"
            )
        }

        let unverifiedInputCount = externalCompatibility.filter {
            $0.inputSwitchingState == DisplayCapabilityState.unknown.rawValue
        }.count

        if unverifiedInputCount > 0 {
            return WorkspaceSetupReadinessItem(
                id: "input-routing",
                title: L10n.string("workspace.setup.readiness.inputs.title", "Input-Routing"),
                detail: L10n.format(
                    "workspace.setup.readiness.inputs.unverified",
                    "%d Input-Ziel(e) vorbereitet; DDC/CI-Readback noch prüfen.",
                    inputDeviceCount
                ),
                state: .action,
                systemImage: "cable.connector"
            )
        }

        return WorkspaceSetupReadinessItem(
            id: "input-routing",
            title: L10n.string("workspace.setup.readiness.inputs.title", "Input-Routing"),
            detail: L10n.format(
                "workspace.setup.readiness.inputs.ready",
                "%d Input-Ziel(e) für Profile verfügbar.",
                inputDeviceCount
            ),
            state: inputDeviceCount >= externalDisplayCount ? .ready : .warning,
            systemImage: "cable.connector"
        )
    }
}
