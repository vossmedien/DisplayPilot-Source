import Foundation

extension DiagnosticsReportService {
    static func compatibilitySummary(
        displays: [DimmableDisplay],
        hardwareDevicesByID: [UInt32: DisplayHardwareDevice],
        inputDevices: [DisplayInputDevice],
        ddcDiagnostics: [DDCBridgeDiagnostic],
        operationalContext: DiagnosticsOperationalQAContext? = nil
    ) -> DiagnosticsCompatibilitySummary {
        let diagnosticsByDisplayID = Dictionary(uniqueKeysWithValues: ddcDiagnostics.map { ($0.display.id, $0) })
        let inputDevicesByDisplayID = Dictionary(uniqueKeysWithValues: inputDevices.compactMap { device in
            device.runtimeDisplayID.map { ($0, device) }
        })

        let displayReports = displayCompatibilityReports(
            displays: displays,
            hardwareDevicesByID: hardwareDevicesByID,
            inputDevicesByDisplayID: inputDevicesByDisplayID,
            diagnosticsByDisplayID: diagnosticsByDisplayID
        )

        let externalReports = displayReports.filter { !$0.isBuiltIn }
        let readyCount = externalReports.filter { $0.state == "ready" }.count
        let partialCount = externalReports.filter { $0.state == "partial" }.count
        let unsupportedCount = externalReports.filter { $0.state == "unsupported" }.count

        let overallState: String
        if externalReports.isEmpty {
            overallState = "builtInOnly"
        } else if unsupportedCount == 0, partialCount == 0 {
            overallState = "ready"
        } else if readyCount > 0 || partialCount > 0 {
            overallState = "partial"
        } else {
            overallState = "unsupported"
        }

        var notes: [String] = []
        if externalReports.isEmpty {
            notes.append(L10n.string(
                "diagnostics.compatibility.note.builtInOnly",
                "Keine externen Displays verbunden; geprüft werden kann nur die integrierte macOS-Displaysteuerung."
            ))
        }
        if externalReports.contains(where: { $0.ddcState == "unknown" }) {
            notes.append(L10n.string(
                "diagnostics.compatibility.note.runHardwareProbe",
                "Hardware-Prüfung mit angeschlossenen externen Displays ausführen, um DDC/CI-Unterstützung zu verifizieren."
            ))
        }
        if externalReports.contains(where: { $0.powerState == "experimental" }) {
            notes.append(L10n.string(
                "diagnostics.compatibility.note.powerExperimental",
                "Physisches Ein/Ausschalten bleibt experimentell und hängt vom jeweiligen Monitor ab."
            ))
        }

        return DiagnosticsCompatibilitySummary(
            overallState: overallState,
            externalDisplayCount: externalReports.count,
            readyDisplayCount: readyCount,
            partialDisplayCount: partialCount,
            unsupportedDisplayCount: unsupportedCount,
            displays: displayReports,
            notes: notes,
            qaChecks: compatibilityQAChecks(
                externalReports: externalReports,
                operationalContext: operationalContext
            )
        )
    }

    private static func displayCompatibilityReports(
        displays: [DimmableDisplay],
        hardwareDevicesByID: [UInt32: DisplayHardwareDevice],
        inputDevicesByDisplayID: [UInt32: DisplayInputDevice],
        diagnosticsByDisplayID: [String: DDCBridgeDiagnostic]
    ) -> [DiagnosticsDisplayCompatibility] {
        var externalOrdinal = 0

        return displays.map { display in
            let externalLabelOrdinal: Int?
            if display.isBuiltIn {
                externalLabelOrdinal = nil
            } else {
                externalOrdinal += 1
                externalLabelOrdinal = externalOrdinal
            }

            return displayCompatibility(
                display: display,
                externalLabelOrdinal: externalLabelOrdinal,
                hardwareDevice: hardwareDevicesByID[display.id],
                inputDevice: inputDevicesByDisplayID[display.id],
                ddcDiagnostic: diagnosticsByDisplayID[DisplayIdentity.identity(for: display).id]
            )
        }
    }

    private static func displayCompatibility(
        display: DimmableDisplay,
        externalLabelOrdinal: Int?,
        hardwareDevice: DisplayHardwareDevice?,
        inputDevice: DisplayInputDevice?,
        ddcDiagnostic: DDCBridgeDiagnostic?
    ) -> DiagnosticsDisplayCompatibility {
        let scaling = hardwareDevice?.capability(.scaling)
        let brightness = hardwareDevice?.capability(.brightness)
        let volume = hardwareDevice?.capability(.volume)
        let inputSwitching = hardwareDevice?.capability(.inputSwitching)
        let power = hardwareDevice?.capability(.power)
        let ddc = hardwareDevice?.capability(.ddc)
        let identity = DisplayIdentity.identity(for: display)

        let ddcState: String
        if display.isBuiltIn {
            ddcState = "unsupported"
        } else if let ddcDiagnostic {
            ddcState = ddcDiagnostic.isAvailable ? "supported" : "unsupported"
        } else {
            ddcState = ddc?.state.rawValue ?? "unknown"
        }

        let scalingState = scaling?.state.rawValue ?? "unknown"
        let brightnessBackend = brightness?.backend.rawValue ?? "unknown"
        let volumeState = volume?.state.rawValue ?? (display.isBuiltIn ? "unsupported" : "unknown")
        let volumeBackend = volume?.backend.rawValue ?? (display.isBuiltIn ? "unsupported" : "unknown")
        let inputSwitchingState = inputSwitching?.state.rawValue ?? "unknown"
        let powerState = power?.state.rawValue ?? "unknown"
        let inputBackend = inputDevice?.backend.rawValue ?? (
            inputSwitching?.state == .supported ? inputSwitching?.backend.rawValue : nil
        )

        let state: String
        if display.isBuiltIn {
            state = "ready"
        } else if ddcState == "supported" || inputBackend == InputSwitchBackend.webOS.rawValue {
            state = "ready"
        } else if scaling?.state == .supported || brightness?.state == .supported {
            state = "partial"
        } else {
            state = "unsupported"
        }

        var notes: [String] = []
        if display.isBuiltIn {
            notes.append(L10n.string(
                "diagnostics.display.note.builtIn",
                "Internes Display: DDC/CI wird nicht erwartet; macOS-Steuerung wird verwendet."
            ))
        } else {
            if ddcState == "unknown" {
                notes.append(L10n.string(
                    "diagnostics.display.note.ddcUnknown",
                    "DDC/CI-Unterstützung wurde noch nicht verifiziert; Hardware-Prüfung mit verbundenem Display ausführen."
                ))
            } else if ddcState == "unsupported" {
                notes.append(L10n.string(
                    "diagnostics.display.note.ddcUnsupported",
                    "Die DDC/CI-Bridge hat keinen stabilen Hardware-Pfad für dieses Display gefunden."
                ))
            }

            if brightnessBackend == DisplayCapabilityBackend.softwareDimming.rawValue {
                notes.append(L10n.string(
                    "diagnostics.display.note.softwareDimming",
                    "Hardware-Helligkeit ist nicht verifiziert; Software-Abdunklung ist verfügbar."
                ))
            }

            if inputSwitchingState != DisplayCapabilityState.supported.rawValue {
                notes.append(L10n.string(
                    "diagnostics.display.note.inputUnconfirmed",
                    "Input-Wechsel ist für dieses Display nicht bestätigt."
                ))
            }

            if powerState == DisplayCapabilityState.experimental.rawValue {
                notes.append(L10n.string(
                    "diagnostics.display.note.powerExperimental",
                    "Physisches Ein/Ausschalten ist für dieses Display experimentell."
                ))
            }
        }

        return DiagnosticsDisplayCompatibility(
            id: PrivacyRedactor.redactedStableIdentifier(identity.id),
            label: display.isBuiltIn ? "built-in" : "external-\(externalLabelOrdinal ?? 1)",
            state: state,
            isBuiltIn: display.isBuiltIn,
            inputBackend: inputBackend,
            ddcState: ddcState,
            brightnessBackend: brightnessBackend,
            volumeState: volumeState,
            volumeBackend: volumeBackend,
            inputSwitchingState: inputSwitchingState,
            powerState: powerState,
            scalingState: scalingState,
            notes: notes
        )
    }
}
