import Foundation

protocol ProcessRunning: Sendable {
    func run(executable: String, arguments: [String]) throws -> ProcessResult
    func run(_ request: ProcessExecutionRequest) async throws -> ProcessResult
}

extension ProcessRunning {
    func run(_ request: ProcessExecutionRequest) async throws -> ProcessResult {
        try await Task.detached(priority: .utility) {
            try run(executable: request.executableURL.path, arguments: request.arguments)
        }.value
    }
}

struct ProcessRunner: ProcessRunning {
    func run(executable: String, arguments: [String]) throws -> ProcessResult {
        let request = ProcessExecutionRequest(
            executableURL: URL(fileURLWithPath: executable),
            arguments: arguments
        )
        return try ProcessExecutionSession(request: request).executeSynchronously()
    }

    func run(_ request: ProcessExecutionRequest) async throws -> ProcessResult {
        let session = ProcessExecutionSession(request: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                session.start { result in
                    continuation.resume(with: result)
                }
            }
        } onCancel: {
            session.cancel()
        }
    }
}
