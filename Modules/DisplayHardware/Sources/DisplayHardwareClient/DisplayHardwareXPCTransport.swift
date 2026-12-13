import DisplayHardwareIPC
import Foundation

public enum DisplayHardwareTransportError: LocalizedError, Equatable {
    case cancelled
    case serviceUnavailable
    case invalidResponse
    case requestMismatch
    case timedOut
    case connectionInvalidated

    public var errorDescription: String? {
        switch self {
        case .cancelled:
            "Die Hardwareanfrage wurde abgebrochen."
        case .serviceUnavailable:
            "Der isolierte Hardwaredienst ist nicht verfügbar."
        case .invalidResponse:
            "Der isolierte Hardwaredienst hat ungültige Daten geliefert."
        case .requestMismatch:
            "Die Hardwareantwort gehört zu einer anderen Anfrage."
        case .timedOut:
            "Der Hardwaredienst wurde nach Erreichen der Sicherheitsfrist neu gestartet."
        case .connectionInvalidated:
            "Die Verbindung zum Hardwaredienst wurde beendet."
        }
    }
}

public protocol DisplayHardwareTransport: Sendable {
    func execute(_ request: DisplayHardwareRequest) async throws -> DisplayHardwareResponse
}

public struct DisplayHardwareXPCTransport: DisplayHardwareTransport, Sendable {
    public static let productionServiceName = "de.vossmedien.DisplayPilot.HardwareXPC"
    public static let hardDeadline: TimeInterval = 2.1

    public let serviceName: String
    public let deadline: TimeInterval
    private let onWorkerTermination: (@Sendable (Int32) -> Void)?

    public init(
        serviceName: String? = nil,
        deadline: TimeInterval = DisplayHardwareXPCTransport.hardDeadline,
        onWorkerTermination: (@Sendable (Int32) -> Void)? = nil
    ) {
        self.serviceName = serviceName ?? Self.configuredServiceName()
        self.deadline = min(max(deadline, 0.05), Self.hardDeadline)
        self.onWorkerTermination = onWorkerTermination
    }

    public func execute(_ request: DisplayHardwareRequest) async throws -> DisplayHardwareResponse {
        let restartGate = DisplayHardwareWorkerRestartGate.shared
        let connectionRole: DisplayHardwareWorkerConnectionRole
        do {
            connectionRole = try await restartGate.acquireConnectionRole(
                serviceName: serviceName
            )
        } catch {
            throw DisplayHardwareTransportError.cancelled
        }
        guard connectionRole == .recoveryLeader else {
            return try await executeOnce(request)
        }
        do {
            let response = try await executeDuringRecovery(request)
            restartGate.completeRecovery(serviceName: serviceName)
            return response
        } catch {
            restartGate.recoveryFailed(serviceName: serviceName)
            if error is CancellationError {
                throw DisplayHardwareTransportError.cancelled
            }
            throw error
        }
    }

    private func executeDuringRecovery(
        _ request: DisplayHardwareRequest
    ) async throws -> DisplayHardwareResponse {
        do {
            return try await executeOnce(request)
        } catch DisplayHardwareTransportError.serviceUnavailable {
            // The first post-kill connection drains launchd's inactive entry.
            try await Task.sleep(nanoseconds: 2_500_000_000)
        }
        do {
            return try await executeOnce(request)
        } catch DisplayHardwareTransportError.serviceUnavailable {
            // A second PID-less handshake completes embedded-service removal.
            try await Task.sleep(nanoseconds: 250_000_000)
            return try await executeOnce(request)
        }
    }

    private func executeOnce(_ request: DisplayHardwareRequest) async throws -> DisplayHardwareResponse {
        let control = DisplayHardwareXPCRequestControl(
            request: request,
            serviceName: serviceName,
            deadline: deadline,
            onWorkerTermination: onWorkerTermination
        )
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                control.start(continuation)
            }
        } onCancel: {
            control.cancel()
        }
    }

    private static func configuredServiceName(bundle: Bundle = .main) -> String {
        bundle.object(
            forInfoDictionaryKey: "DisplayPilotHardwareXPCServiceName"
        ) as? String ?? productionServiceName
    }
}
