import DisplayHardwareIPC

extension DDCInputSwitchingService {
    static func statusDescription(for status: Int32) -> String {
        switch status {
        case DisplayHardwareStatus.success:
            return "bereit"
        case DisplayHardwareStatus.displayNotFound:
            return "kein Display-Match im klassischen IOKit-DDC-Pfad"
        case DisplayHardwareStatus.framebufferNotFound:
            return "kein nutzbarer Framebuffer"
        case DisplayHardwareStatus.noI2CBus:
            return L10n.string("ddc.status.noI2CBus", "kein DDC/I2C-Bus verfügbar")
        case DisplayHardwareStatus.interfaceOpenFailed:
            return L10n.string("ddc.status.interfaceOpenFailed", "DDC/I2C-Interface konnte nicht geöffnet werden")
        case DisplayHardwareStatus.sendFailed:
            return "DDC-Nachricht konnte nicht gesendet werden"
        case DisplayHardwareStatus.requestFailed:
            return "DDC-Request wurde abgelehnt"
        case DisplayHardwareStatus.invalidArgument:
            return L10n.string("ddc.status.invalidArgument", "ungültige Display-IDs")
        case DisplayHardwareStatus.avServiceNotFound:
            return L10n.string("ddc.status.avServiceNotFound", "kein Apple-Silicon-DCP/IOAV-Service für dieses Display gefunden")
        case DisplayHardwareStatus.avServiceSendFailed:
            return "Apple-Silicon-DCP/IOAV-Service hat die DDC-Nachricht abgelehnt"
        case DisplayHardwareStatus.malformedReply:
            return "DDC/CI-Antwort hatte ein ungültiges Frameformat"
        case DisplayHardwareStatus.unsupportedVCP:
            return "Display meldet den DDC/CI-Befehl als nicht unterstützt"
        case DisplayHardwareStatus.checksumFailed:
            return "DDC/CI-Antwort hatte eine ungültige Prüfsumme"
        case DisplayHardwareStatus.workerTimedOut:
            return "isolierter Hardwaredienst wurde nach Zeitüberschreitung neu gestartet"
        case DisplayHardwareStatus.busQuarantined:
            return "Hardwarebus ist nach wiederholten Fehlern vorübergehend geschützt"
        case DisplayHardwareStatus.workerSuspended:
            return "Hardwarezugriffe sind während Lock oder Sleep ausgesetzt"
        case DisplayHardwareStatus.workerUnavailable:
            return "isolierter Hardwaredienst ist nicht verfügbar"
        case DisplayHardwareStatus.operationSuperseded:
            return "Hardwarewert wurde durch eine neuere Eingabe ersetzt"
        default:
            return "unbekannter DDC-Status"
        }
    }

    func performDDCStatusOperation<T: Sendable>(
        displayName: String,
        retries: Int = 1,
        operation: @escaping @Sendable () async -> (Int32, T)
    ) async throws -> T {
        let interval = DisplayPilotPerformanceTracer.begin("DDC-Command", budgetMilliseconds: 2_000)
        defer { DisplayPilotPerformanceTracer.end(interval) }
        var lastError: Error?

        for attempt in 0...retries {
            do {
                let result = await operation()
                guard result.0 == DisplayHardwareStatus.success else {
                    throw InputSwitchError.ddcOperationFailed(result.0)
                }
                return result.1
            } catch let timeout as InputSwitchError {
                if case .ddcOperationTimedOut = timeout {
                    throw timeout
                }
                lastError = timeout
                guard attempt < retries else {
                    throw timeout
                }

                try? await Task.sleep(nanoseconds: 120_000_000)
            } catch {
                lastError = error
                guard attempt < retries else {
                    throw error
                }

                try? await Task.sleep(nanoseconds: 120_000_000)
            }
        }

        throw lastError ?? InputSwitchError.ddcOperationFailed(DisplayHardwareStatus.requestFailed)
    }

    static func capability(forDDCError error: Error) -> DDCCapabilityState {
        guard let inputError = error as? InputSwitchError else {
            return .flaky
        }

        switch inputError {
        case .ddcDisplayNotConnected:
            return .temporarilyUnavailable
        case .ddcOperationTimedOut:
            return .temporarilyUnavailable
        case .ddcOperationFailed(let status):
            switch status {
            case DisplayHardwareStatus.noI2CBus,
                 DisplayHardwareStatus.invalidArgument,
                 DisplayHardwareStatus.unsupportedVCP:
                return .unsupported
            case DisplayHardwareStatus.busQuarantined:
                return .quarantined
            case DisplayHardwareStatus.workerTimedOut,
                 DisplayHardwareStatus.workerSuspended,
                 DisplayHardwareStatus.workerUnavailable,
                 DisplayHardwareStatus.displayNotFound,
                 DisplayHardwareStatus.framebufferNotFound,
                 DisplayHardwareStatus.interfaceOpenFailed,
                 DisplayHardwareStatus.avServiceNotFound:
                return .temporarilyUnavailable
            default:
                return .flaky
            }
        default:
            return .flaky
        }
    }

    func capability(forDDCError error: Error) -> DDCCapabilityState {
        Self.capability(forDDCError: error)
    }

    func state(forDDCError error: Error) -> DisplayCapabilityState {
        capability(forDDCError: error).presentationState
    }

    func offMessage(displayName: String, strategy: DDCPhysicalPowerStrategy) -> String {
        switch strategy {
        case .standby:
            L10n.format("power.ddc.off.sent", "%@ Standby gesendet.", displayName)
        case .powerButtonOff:
            L10n.format("power.ddc.powerButtonOff.sent", "%@ Power-Off gesendet.", displayName)
        }
    }

}
