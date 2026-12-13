import Foundation

extension DisplayPilotUIQAMode {
    static func requestsRegularApplicationActivation(
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> Bool {
        arguments.contains("--ui-qa-regular-app")
    }
}
