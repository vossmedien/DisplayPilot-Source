import Foundation

extension WebOSInputSwitchingService {
    func launchInputApp(
        to task: URLSessionWebSocketTask,
        plan: WebOSInputSwitchPlan
    ) async throws {
        guard let appID = plan.launchAppID else {
            throw InputSwitchError.unexpectedWebOSResponse(
                L10n.format("input.error.noHDMIFallback", "Kein HDMI-App-Fallback für %@.", plan.inputID)
            )
        }

        try await launchInputApp(to: task, appID: appID)
    }

    func launchInputApp(
        to task: URLSessionWebSocketTask,
        appID: String
    ) async throws {
        try await sendRequest(
            to: task,
            uri: "ssap://system.launcher/launch",
            payload: ["id": appID]
        )
    }

    func launchInputAppIfAvailable(
        to task: URLSessionWebSocketTask,
        appID: String?
    ) async throws -> Bool {
        guard let appID else {
            return false
        }

        try await launchInputApp(to: task, appID: appID)
        return true
    }

    func inputID(forAppID appID: String?) -> String? {
        switch appID {
        case "com.webos.app.hdmi1":
            return "HDMI_1"
        case "com.webos.app.hdmi2":
            return "HDMI_2"
        case "com.webos.app.hdmi3":
            return "HDMI_3"
        case "com.webos.app.hdmi4":
            return "HDMI_4"
        default:
            return nil
        }
    }

    func webOSError(from response: [String: Any]) -> InputSwitchError {
        let message = (response["error"] as? String) ?? response.description
        if message.localizedCaseInsensitiveContains("401") ||
            message.localizedCaseInsensitiveContains("insufficient permissions") {
            return .webOSPermissionDenied(message)
        }

        return .unexpectedWebOSResponse(response.description)
    }

    func sendRequest(
        to task: URLSessionWebSocketTask,
        uri: String,
        payload: [String: Any]
    ) async throws {
        _ = try await sendRequestForPayload(to: task, uri: uri, payload: payload)
    }

    func sendRequestForPayload(
        to task: URLSessionWebSocketTask,
        uri: String,
        payload: [String: Any]
    ) async throws -> [String: Any] {
        let requestID = "request-\(UUID().uuidString)"
        try await sendMessage(
            to: task,
            message: [
                "type": "request",
                "id": requestID,
                "uri": uri,
                "payload": payload
            ]
        )

        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            let response = try await receiveDictionary(from: task)
            if let type = response["type"] as? String, type == "error" {
                throw webOSError(from: response)
            }

            guard response["id"] as? String == requestID else {
                continue
            }

            if let payload = response["payload"] as? [String: Any] {
                return payload
            }

            return [:]
        }

        throw InputSwitchError.missingWebOSResponse
    }

    func sendMessage(
        to task: URLSessionWebSocketTask,
        message: [String: Any]
    ) async throws {
        let data = try JSONSerialization.data(withJSONObject: message, options: [])
        guard let json = String(data: data, encoding: .utf8) else {
            throw InputSwitchError.unexpectedWebOSResponse("JSON konnte nicht erzeugt werden.")
        }

        try await task.send(.string(json))
    }

    func receiveDictionary(from task: URLSessionWebSocketTask) async throws -> [String: Any] {
        let message = try await task.receive()
        let data: Data

        switch message {
        case .data(let receivedData):
            data = receivedData
        case .string(let string):
            guard let stringData = string.data(using: .utf8) else {
                throw InputSwitchError.missingWebOSResponse
            }
            data = stringData
        @unknown default:
            throw InputSwitchError.missingWebOSResponse
        }

        guard let dictionary = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw InputSwitchError.unexpectedWebOSResponse(String(data: data, encoding: .utf8) ?? "<binary>")
        }

        return dictionary
    }
}
