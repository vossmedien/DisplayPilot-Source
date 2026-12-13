import Foundation

public protocol ExportCancellationChecking: Sendable {
    func checkCancellation() throws
}

public struct TaskExportCancellationChecker: ExportCancellationChecking {
    public init() {}

    public func checkCancellation() throws {
        try Task<Never, Never>.checkCancellation()
    }
}

public struct NeverCancelledExportChecker: ExportCancellationChecking {
    public init() {}
    public func checkCancellation() throws {}
}
