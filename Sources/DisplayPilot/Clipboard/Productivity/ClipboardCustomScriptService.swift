import Foundation

actor ClipboardCustomScriptService {
    private static let maximumInputBytes = 2 * 1_024 * 1_024
    private static let maximumOutputBytes = 20 * 1_024 * 1_024

    private let processRunner: any ProcessRunning
    private let fileManager: FileManager
    private let helperExecutableURL: @Sendable () -> URL
    private let featureRuntimeAccessProvider: ClipboardFeatureRuntimeAccessProvider
    private nonisolated let cancellationState = ClipboardCustomScriptCancellationState()

    init(
        processRunner: any ProcessRunning = ProcessRunner(),
        fileManager: FileManager = .default,
        featureRuntimeAccessProvider: @escaping ClipboardFeatureRuntimeAccessProvider = { _ in true },
        helperExecutableURL: @escaping @Sendable () -> URL = {
            Bundle.main.bundleURL
                .appendingPathComponent("Contents", isDirectory: true)
                .appendingPathComponent("Helpers", isDirectory: true)
                .appendingPathComponent("DisplayPilotScriptRunner", isDirectory: false)
        }
    ) {
        self.processRunner = processRunner
        self.fileManager = fileManager
        self.featureRuntimeAccessProvider = featureRuntimeAccessProvider
        self.helperExecutableURL = helperExecutableURL
    }

    func run(_ script: ClipboardCustomScript, input: String) async throws -> String {
        let cancellationGeneration = cancellationState.snapshot()
        try Task.checkCancellation()
        try requireCurrentCancellationGeneration(cancellationGeneration)
        guard await featureRuntimeAccessProvider(.clipboardCustomScripts) else {
            throw ClipboardCustomScriptError.executionFailed
        }
        try Task.checkCancellation()
        try requireCurrentCancellationGeneration(cancellationGeneration)
        guard let script = script.normalized() else {
            throw ClipboardCustomScriptError.invalidScript
        }
        let inputData = Data(input.utf8)
        guard !inputData.isEmpty else { throw ClipboardCustomScriptError.noText }
        guard inputData.count <= Self.maximumInputBytes else {
            throw ClipboardCustomScriptError.inputTooLarge
        }

        let result: ProcessResult
        switch script.language {
        case .javaScript:
            result = try await runJavaScript(
                script,
                input: input,
                cancellationGeneration: cancellationGeneration
            )
        case .shell:
            result = try await runShell(
                script,
                inputData: inputData,
                cancellationGeneration: cancellationGeneration
            )
        }
        try Task.checkCancellation()
        try requireCurrentCancellationGeneration(cancellationGeneration)
        guard await featureRuntimeAccessProvider(.clipboardCustomScripts) else {
            throw ClipboardCustomScriptError.executionFailed
        }
        try requireCurrentCancellationGeneration(cancellationGeneration)
        guard result.succeeded else { throw ClipboardCustomScriptError.executionFailed }
        guard !result.output.isEmpty else { throw ClipboardCustomScriptError.emptyOutput }
        guard result.output.utf8.count <= Self.maximumOutputBytes else {
            throw ClipboardCustomScriptError.outputTooLarge
        }
        return result.output
    }

    nonisolated func cancelAll() {
        cancellationState.cancelAll()
    }

    private func runJavaScript(
        _ script: ClipboardCustomScript,
        input: String,
        cancellationGeneration: UInt64
    ) async throws -> ProcessResult {
        let executableURL = helperExecutableURL()
        guard fileManager.isExecutableFile(atPath: executableURL.path) else {
            throw ClipboardCustomScriptError.runnerUnavailable
        }
        let payload = try JSONEncoder().encode(
            ClipboardJavaScriptRunnerRequest(source: script.source, input: input)
        )
        return try await runWithRuntimeGate(ProcessExecutionRequest(
            executableURL: executableURL,
            environment: minimalEnvironment,
            currentDirectoryURL: fileManager.homeDirectoryForCurrentUser,
            timeoutSeconds: script.timeoutSeconds,
            maximumOutputBytes: Self.maximumOutputBytes + 1,
            standardInput: payload
        ), cancellationGeneration: cancellationGeneration)
    }

    private func runShell(
        _ script: ClipboardCustomScript,
        inputData: Data,
        cancellationGeneration: UInt64
    ) async throws -> ProcessResult {
        let directory = fileManager.temporaryDirectory
            .appendingPathComponent("displaypilot-script-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        defer { try? fileManager.removeItem(at: directory) }

        let scriptURL = directory.appendingPathComponent("script.zsh", isDirectory: false)
        try Data(script.source.utf8).write(to: scriptURL, options: [.atomic])
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptURL.path)
        return try await runWithRuntimeGate(ProcessExecutionRequest(
            executableURL: URL(fileURLWithPath: "/bin/zsh"),
            arguments: ["-f", scriptURL.path],
            environment: minimalEnvironment,
            currentDirectoryURL: fileManager.homeDirectoryForCurrentUser,
            timeoutSeconds: script.timeoutSeconds,
            maximumOutputBytes: Self.maximumOutputBytes + 1,
            standardInput: inputData
        ), cancellationGeneration: cancellationGeneration)
    }

    private var minimalEnvironment: [String: String] {
        [
            "DISPLAYPILOT_SCRIPT": "1",
            "HOME": fileManager.homeDirectoryForCurrentUser.path,
            "LANG": "en_US.UTF-8",
            "PATH": "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        ]
    }

    private func runWithRuntimeGate(
        _ request: ProcessExecutionRequest,
        cancellationGeneration: UInt64
    ) async throws -> ProcessResult {
        try Task.checkCancellation()
        try requireCurrentCancellationGeneration(cancellationGeneration)
        guard await featureRuntimeAccessProvider(.clipboardCustomScripts) else {
            throw ClipboardCustomScriptError.executionFailed
        }
        try Task.checkCancellation()
        try requireCurrentCancellationGeneration(cancellationGeneration)
        let processRunner = processRunner
        let featureRuntimeAccessProvider = featureRuntimeAccessProvider
        let cancellationState = cancellationState
        return try await withThrowingTaskGroup(of: ProcessResult.self) { group in
            group.addTask {
                try await processRunner.run(request)
            }
            group.addTask {
                while true {
                    try await Task.sleep(for: .milliseconds(100))
                    guard cancellationState.isCurrent(cancellationGeneration) else {
                        throw ClipboardCustomScriptError.executionFailed
                    }
                    guard await featureRuntimeAccessProvider(.clipboardCustomScripts) else {
                        throw ClipboardCustomScriptError.executionFailed
                    }
                }
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else {
                throw ClipboardCustomScriptError.executionFailed
            }
            return result
        }
    }

    private func requireCurrentCancellationGeneration(_ generation: UInt64) throws {
        guard cancellationState.isCurrent(generation) else {
            throw ClipboardCustomScriptError.executionFailed
        }
    }
}

private final class ClipboardCustomScriptCancellationState: @unchecked Sendable {
    private let lock = NSLock()
    private var generation: UInt64 = 0

    func snapshot() -> UInt64 {
        lock.withLock { generation }
    }

    func isCurrent(_ candidate: UInt64) -> Bool {
        lock.withLock { generation == candidate }
    }

    func cancelAll() {
        lock.withLock { generation &+= 1 }
    }
}

private struct ClipboardJavaScriptRunnerRequest: Codable {
    let source: String
    let input: String
}

enum ClipboardCustomScriptError: LocalizedError, Equatable, Sendable {
    case invalidScript
    case noText
    case inputTooLarge
    case outputTooLarge
    case runnerUnavailable
    case executionFailed
    case emptyOutput

    var errorDescription: String? {
        switch self {
        case .invalidScript:
            L10n.string("clipboard.script.error.invalid", "Das Skript ist unvollständig oder ungültig.")
        case .noText:
            L10n.string("clipboard.script.error.noText", "Der Eintrag enthält keinen Text für dieses Skript.")
        case .inputTooLarge:
            L10n.string("clipboard.script.error.inputTooLarge", "Der Eingabetext ist für ein Skript zu groß.")
        case .outputTooLarge:
            L10n.string("clipboard.script.error.outputTooLarge", "Die Skriptausgabe ist zu groß.")
        case .runnerUnavailable:
            L10n.string("clipboard.script.error.runner", "Der isolierte JavaScript-Hilfsprozess fehlt.")
        case .executionFailed:
            L10n.string("clipboard.script.error.execution", "Das Skript wurde mit einem Fehler beendet.")
        case .emptyOutput:
            L10n.string("clipboard.script.error.empty", "Das Skript hat keine Ausgabe erzeugt.")
        }
    }
}
