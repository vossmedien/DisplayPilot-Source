import Darwin
import DisplayPilotPowerIPC
import Foundation

/// Only used by the helper's serial worker queue, never by its main run loop or the UI actor.
final class PowerCommandRunner {
    private var timedOutProcess: Process?

    func run(_ arguments: [String]) throws -> String {
        dispatchPrecondition(condition: .notOnQueue(.main))
        // A timed-out writer must finish before any read/restore can overtake it.
        if let timedOutProcess, timedOutProcess.isRunning { throw PowerHelperFailure.commandTimedOut }
        timedOutProcess = nil
        let process = Process()
        let output = Pipe()
        let completion = DispatchSemaphore(value: 0)
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = arguments
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C", "LANG": "C"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in completion.signal() }
        defer {
            try? output.fileHandleForReading.close()
            try? output.fileHandleForWriting.close()
        }
        do { try process.run() } catch { throw PowerHelperFailure.commandFailed }
        try? output.fileHandleForWriting.close()
        if completion.wait(timeout: .now() + 5) == .timedOut {
            // The Process object still owns this running child; no caller supplies a PID.
            if process.isRunning { process.terminate() }
            if completion.wait(timeout: .now() + 1) == .timedOut, process.isRunning {
                kill(process.processIdentifier, SIGKILL)
                _ = completion.wait(timeout: .now() + 2)
            }
            if process.isRunning { timedOutProcess = process }
            throw PowerHelperFailure.commandTimedOut
        }
        guard process.terminationStatus == 0 else { throw PowerHelperFailure.commandFailed }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        guard data.count <= 65_536, let text = String(data: data, encoding: .utf8) else {
            throw PowerHelperFailure.unsupported
        }
        return text
    }
}
