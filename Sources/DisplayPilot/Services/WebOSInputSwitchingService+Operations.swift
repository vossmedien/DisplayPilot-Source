import Foundation

extension WebOSInputSwitchingService {
    func switchInput(
        host: String,
        usesSecureWebSocket: Bool,
        clientKey: String?,
        inputID: String
    ) async throws -> InputSwitchResult {
        let plan = WebOSInputSwitchPlan(inputID: inputID)
        return try await withRegisteredTask(
            host: host,
            usesSecureWebSocket: usesSecureWebSocket,
            clientKey: clientKey,
            resourceTimeout: 45
        ) { task, registeredClientKey in
            do {
                try await sendRequest(
                    to: task,
                    uri: "ssap://tv/switchInput",
                    payload: ["inputId": plan.inputID]
                )
                if try await launchInputAppIfAvailable(to: task, appID: plan.launchAppID) {
                    return InputSwitchResult(message: plan.launchedMessage, clientKey: registeredClientKey)
                }
            } catch InputSwitchError.webOSPermissionDenied {
                try await launchInputApp(to: task, plan: plan)
                return InputSwitchResult(message: plan.launchedMessage, clientKey: registeredClientKey)
            }

            return InputSwitchResult(message: plan.switchedMessage, clientKey: registeredClientKey)
        }
    }

    func requestPairing(
        host: String,
        usesSecureWebSocket: Bool,
        clientKey: String?
    ) async throws -> InputSwitchResult {
        try await withRegisteredTask(
            host: host,
            usesSecureWebSocket: usesSecureWebSocket,
            clientKey: clientKey,
            resourceTimeout: 45
        ) { _, registeredClientKey in
            InputSwitchResult(
                message: "LG Pairing abgeschlossen.",
                clientKey: registeredClientKey
            )
        }
    }

    func currentInput(
        host: String,
        usesSecureWebSocket: Bool,
        clientKey: String?
    ) async throws -> CurrentInputResult {
        try await withRegisteredTask(
            host: host,
            usesSecureWebSocket: usesSecureWebSocket,
            clientKey: clientKey,
            resourceTimeout: 30
        ) { task, registeredClientKey in
            let foregroundPayload = try await sendRequestForPayload(
                to: task,
                uri: "ssap://com.webos.applicationManager/getForegroundAppInfo",
                payload: [:]
            )

            let appID = foregroundPayload["appId"] as? String ??
                foregroundPayload["id"] as? String ??
                (foregroundPayload["app"] as? [String: Any])?["id"] as? String

            return CurrentInputResult(
                inputID: inputID(forAppID: appID),
                clientKey: registeredClientKey
            )
        }
    }

    func currentVolume(
        host: String,
        usesSecureWebSocket: Bool,
        clientKey: String?
    ) async throws -> WebOSVolumeResult {
        try await withRegisteredTask(
            host: host,
            usesSecureWebSocket: usesSecureWebSocket,
            clientKey: clientKey,
            resourceTimeout: 30
        ) { task, registeredClientKey in
            let payload = try await sendRequestForPayload(
                to: task,
                uri: "ssap://audio/getVolume",
                payload: [:]
            )

            return WebOSVolumeResult(
                normalizedVolume: try normalizedVolume(from: payload),
                isMuted: muted(from: payload),
                clientKey: registeredClientKey
            )
        }
    }

    func setVolume(
        host: String,
        usesSecureWebSocket: Bool,
        clientKey: String?,
        normalizedVolume: Double
    ) async throws -> InputSwitchResult {
        let volume = Int((min(max(normalizedVolume, 0), 1) * 100).rounded())
        return try await withRegisteredTask(
            host: host,
            usesSecureWebSocket: usesSecureWebSocket,
            clientKey: clientKey,
            resourceTimeout: 30
        ) { task, registeredClientKey in
            try await sendRequest(
                to: task,
                uri: "ssap://audio/setVolume",
                payload: ["volume": volume]
            )

            return InputSwitchResult(
                message: L10n.format("hardware.volume.webOS.applied", "LG Lautstärke auf %d%% gesetzt.", volume),
                clientKey: registeredClientKey
            )
        }
    }

    func setMuted(
        host: String,
        usesSecureWebSocket: Bool,
        clientKey: String?,
        isMuted: Bool
    ) async throws -> InputSwitchResult {
        try await withRegisteredTask(
            host: host,
            usesSecureWebSocket: usesSecureWebSocket,
            clientKey: clientKey,
            resourceTimeout: 30
        ) { task, registeredClientKey in
            try await sendRequest(
                to: task,
                uri: "ssap://audio/setMute",
                payload: ["mute": isMuted]
            )

            return InputSwitchResult(
                message: L10n.string(
                    isMuted ? "hardware.volume.webOS.muted" : "hardware.volume.webOS.unmuted",
                    isMuted ? "LG stummgeschaltet." : "LG Ton eingeschaltet."
                ),
                clientKey: registeredClientKey
            )
        }
    }

    func turnOff(
        host: String,
        usesSecureWebSocket: Bool,
        clientKey: String?
    ) async throws -> DisplayPowerResult {
        try await withRegisteredTask(
            host: host,
            usesSecureWebSocket: usesSecureWebSocket,
            clientKey: clientKey,
            resourceTimeout: 30
        ) { task, registeredClientKey in
            try await sendRequest(
                to: task,
                uri: "ssap://system/turnOff",
                payload: [:]
            )

            return DisplayPowerResult(
                message: L10n.string("power.lg.off.sent", "LG Ausschalten gesendet."),
                clientKey: registeredClientKey
            )
        }
    }

    func normalizedVolume(from payload: [String: Any]) throws -> Double {
        let rawValue = payload["volume"] ??
            (payload["volumeStatus"] as? [String: Any])?["volume"] ??
            (payload["status"] as? [String: Any])?["volume"]

        if let value = rawValue as? NSNumber {
            return min(max(value.doubleValue / 100.0, 0), 1)
        }

        if let value = rawValue as? String,
           let doubleValue = Double(value) {
            return min(max(doubleValue / 100.0, 0), 1)
        }

        throw InputSwitchError.unexpectedWebOSResponse(payload.description)
    }

    func muted(from payload: [String: Any]) -> Bool? {
        let rawValue = payload["muted"] ??
            payload["mute"] ??
            (payload["volumeStatus"] as? [String: Any])?["muted"] ??
            (payload["volumeStatus"] as? [String: Any])?["mute"] ??
            (payload["status"] as? [String: Any])?["muted"] ??
            (payload["status"] as? [String: Any])?["mute"]

        if let value = rawValue as? Bool {
            return value
        }

        if let value = rawValue as? NSNumber {
            return value.boolValue
        }

        if let value = rawValue as? String {
            switch value.lowercased() {
            case "true", "1", "yes", "muted":
                return true
            case "false", "0", "no", "unmuted":
                return false
            default:
                return nil
            }
        }

        return nil
    }
}
