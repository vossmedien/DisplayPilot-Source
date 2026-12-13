import Foundation

extension WorkspaceSetupReadinessSummary {
    static func monitorItems(_ compatibility: [DiagnosticsDisplayCompatibility]) -> [WorkspaceSetupReadinessItem] {
        compatibility.map { display in
            WorkspaceSetupReadinessItem(
                id: "monitor-\(display.label)",
                title: L10n.format("workspace.setup.readiness.monitor.title", "Monitor %@", display.label),
                detail: monitorDetail(display),
                state: monitorState(display),
                systemImage: "display"
            )
        }
    }

    static func monitorState(_ display: DiagnosticsDisplayCompatibility) -> WorkspaceSetupReadinessState {
        if display.ddcState == DisplayCapabilityState.unknown.rawValue {
            return .action
        }

        switch display.state {
        case "ready":
            return display.powerState == DisplayCapabilityState.experimental.rawValue ? .warning : .ready
        case "partial":
            return .warning
        case "unsupported":
            return .warning
        default:
            return .info
        }
    }

    static func monitorDetail(_ display: DiagnosticsDisplayCompatibility) -> String {
        L10n.format(
            "workspace.setup.readiness.monitor.detail",
            "Helligkeit: %@ · Ton: %@ · Input: %@ · Power: %@",
            brightnessTitle(display.brightnessBackend),
            volumeTitle(state: display.volumeState, backend: display.volumeBackend),
            inputTitle(display.inputSwitchingState),
            powerTitle(display.powerState)
        )
    }

    static func brightnessTitle(_ backend: String) -> String {
        switch backend {
        case DisplayCapabilityBackend.ddcCI.rawValue:
            L10n.string("workspace.setup.readiness.brightness.ddc", "Hardware")
        case DisplayCapabilityBackend.macOS.rawValue:
            L10n.string("workspace.setup.readiness.brightness.macOS", "macOS")
        case DisplayCapabilityBackend.softwareDimming.rawValue:
            L10n.string("workspace.setup.readiness.brightness.software", "Software-Abdunklung")
        default:
            L10n.string("hardware.capability.unknown", "Unbekannt")
        }
    }

    static func volumeTitle(state: String, backend: String) -> String {
        if state == DisplayCapabilityState.supported.rawValue {
            switch backend {
            case DisplayCapabilityBackend.webOS.rawValue:
                return "webOS"
            case DisplayCapabilityBackend.ddcCI.rawValue:
                return "DDC/CI"
            default:
                return L10n.string("workspace.setup.readiness.volume.supported", "verfügbar")
            }
        }

        switch state {
        case DisplayCapabilityState.unsupported.rawValue:
            return L10n.string("workspace.setup.readiness.volume.unsupported", "nicht unterstützt")
        case DisplayCapabilityState.unknown.rawValue:
            return L10n.string("workspace.setup.readiness.volume.unknown", "ungeprüft")
        default:
            return L10n.string("hardware.capability.unknown", "Unbekannt")
        }
    }

    static func inputTitle(_ state: String) -> String {
        switch state {
        case DisplayCapabilityState.supported.rawValue:
            L10n.string("workspace.setup.readiness.input.supported", "bestätigt")
        case DisplayCapabilityState.unsupported.rawValue:
            L10n.string("workspace.setup.readiness.input.unsupported", "nicht unterstützt")
        case DisplayCapabilityState.unknown.rawValue:
            L10n.string("workspace.setup.readiness.input.unknown", "ungeprüft")
        default:
            L10n.string("hardware.capability.unknown", "Unbekannt")
        }
    }

    static func powerTitle(_ state: String) -> String {
        switch state {
        case DisplayCapabilityState.supported.rawValue:
            L10n.string("workspace.setup.readiness.power.supported", "verfügbar")
        case DisplayCapabilityState.experimental.rawValue:
            L10n.string("workspace.setup.readiness.power.experimental", "experimentell")
        case DisplayCapabilityState.unsupported.rawValue:
            L10n.string("workspace.setup.readiness.power.unsupported", "nicht unterstützt")
        case DisplayCapabilityState.unknown.rawValue:
            L10n.string("workspace.setup.readiness.power.unknown", "ungeprüft")
        default:
            L10n.string("hardware.capability.unknown", "Unbekannt")
        }
    }
}
