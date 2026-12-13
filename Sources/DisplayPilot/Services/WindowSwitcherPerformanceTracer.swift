import Foundation
import OSLog

enum WindowSwitcherPerformanceTracer {
    private static let logger = Logger(
        subsystem: DisplayPilotLog.subsystem,
        category: "WindowSwitcherPerformance"
    )
    private static let signposter = OSSignposter(logger: logger)

    static func event(_ name: StaticString) {
        signposter.emitEvent(name)
    }

    static func slowPath(_ message: String) {
        logger.warning("\(message, privacy: .public)")
    }
}
