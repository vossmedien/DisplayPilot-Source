import Foundation

extension DisplayPilotLaunchRequest {
    static func parseWindowUIQA(arguments: [String]) -> DisplayPilotLaunchRequest? {
        if let value = argumentValue(
            prefix: "--ui-qa-window-tab-seed=",
            arguments: arguments
        ) {
            return .windowTabSeedQA(bundleIdentifier: value)
        }
        if let value = argumentValue(
            prefix: "--ui-qa-window-tab-next=",
            arguments: arguments
        ) {
            return .windowTabNextQA(groupID: value)
        }
        if let value = argumentValue(
            prefix: "--ui-qa-window-tab-layout-roundtrip=",
            arguments: arguments
        ) {
            return .windowTabLayoutRoundtripQA(groupID: value)
        }
        if let value = argumentValue(
            prefix: "--ui-qa-window-shake-hud=",
            arguments: arguments
        ) {
            return .windowShakeHUDQA(bundleIdentifier: value)
        }
        return nil
    }

    private static func argumentValue(prefix: String, arguments: [String]) -> String? {
        guard let argument = arguments.first(where: { $0.hasPrefix(prefix) }) else {
            return nil
        }
        let value = String(argument.dropFirst(prefix.count))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }
}
