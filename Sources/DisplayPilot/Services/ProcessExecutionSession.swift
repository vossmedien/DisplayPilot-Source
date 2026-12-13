import Darwin
import DisplayPilotPrivateBridge
import Foundation

final class ProcessExecutionSession: @unchecked Sendable {
    typealias Completion = @Sendable (Result<ProcessResult, any Error>) -> Void
    private enum StopReason { case timeout, cancelled }

    private let request: ProcessExecutionRequest
    private let lock = NSLock()
    private let io: ProcessExecutionIO
    private var completion: Completion?
    private var processGroupID: Int32?
    private var processExit: (status: Int32, waitError: Int32)?
    private var groupTermination: ProcessGroupTermination?
    private var groupTerminationStatus: Int32?
    private var timeoutWorkItem: DispatchWorkItem?
    private var stopReason: StopReason?
    private var didStart = false
    private var didFinish = false
    private var isFinalizing = false

    init(request: ProcessExecutionRequest) {
        self.request = request
        io = ProcessExecutionIO(maximumOutputBytes: request.maximumOutputBytes)
    }

    func start(completion: @escaping Completion) {
        let accepted = lock.withLock { () -> Bool in
            guard !didStart, !didFinish else { return false }
            didStart = true
            self.completion = completion
            return true
        }
        guard accepted else {
            completion(.failure(ProcessRunnerError.cancelled))
            return
        }
        if let reason = lock.withLock({ stopReason }) {
            finish(.failure(error(for: reason)))
            return
        }

        let spawned: DPSpawnedProcess
        do {
            spawned = try spawnProcess()
        } catch {
            finish(.failure(error))
            return
        }
        io.configure(for: spawned)
        let pendingStop = lock.withLock { () -> StopReason? in
            processGroupID = spawned.process_group_id
            return stopReason
        }
        startWaiter(for: spawned.process_id)
        io.writeStandardInput(request.standardInput)
        if pendingStop != nil {
            startGroupTerminationIfNeeded()
        } else {
            scheduleTimeout()
        }
    }

    func cancel() { stop(for: .cancelled) }

    func executeSynchronously() throws -> ProcessResult {
        let resultBox = ProcessExecutionResultBox()
        let semaphore = DispatchSemaphore(value: 0)
        start { result in
            resultBox.set(result)
            semaphore.signal()
        }
        semaphore.wait()
        return try resultBox.get().get()
    }

    private func spawnProcess() throws -> DPSpawnedProcess {
        var spawned = DPSpawnedProcess()
        let status = DPSpawnProcessInNewProcessGroup(
            request.executableURL.path,
            request.arguments,
            request.environment,
            request.currentDirectoryURL?.path,
            &spawned
        )
        guard status == 0 else {
            throw ProcessRunnerError.launchFailed(String(cString: strerror(status)))
        }
        guard spawned.process_id > 1,
              spawned.process_group_id == spawned.process_id
        else {
            [spawned.standard_input_fd, spawned.standard_output_fd, spawned.standard_error_fd]
                .filter { $0 >= 0 }
                .forEach { _ = Darwin.close($0) }
            if spawned.process_id > 1 {
                _ = kill(spawned.process_id, SIGKILL)
                var status: Int32 = 0
                _ = DPWaitForSpawnedProcess(spawned.process_id, &status)
            }
            throw ProcessRunnerError.launchFailed("Process group isolation failed")
        }
        return spawned
    }

    private func startWaiter(for processID: Int32) {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var status: Int32 = 0
            let waitError = DPWaitForSpawnedProcess(processID, &status)
            self?.processTerminated(status: status, waitError: waitError)
        }
    }

    private func scheduleTimeout() {
        let item = DispatchWorkItem { [weak self] in self?.stop(for: .timeout) }
        let accepted = lock.withLock { () -> Bool in
            guard !didFinish, stopReason == nil else { return false }
            timeoutWorkItem = item
            return true
        }
        guard accepted else { return }
        DispatchQueue.global(qos: .utility).asyncAfter(
            deadline: .now() + request.timeoutSeconds,
            execute: item
        )
    }

    private func stop(for reason: StopReason) {
        let accepted = lock.withLock { () -> Bool in
            guard !didFinish, stopReason == nil else { return false }
            stopReason = reason
            timeoutWorkItem?.cancel()
            timeoutWorkItem = nil
            return true
        }
        guard accepted else { return }
        io.closeStandardInput()
        startGroupTerminationIfNeeded()
    }

    private func startGroupTerminationIfNeeded() {
        let termination = lock.withLock { () -> ProcessGroupTermination? in
            guard !didFinish,
                  groupTermination == nil,
                  let processGroupID,
                  stopReason != nil || processExit != nil
            else { return nil }
            let termination = ProcessGroupTermination(processGroupID: processGroupID)
            groupTermination = termination
            return termination
        }
        termination?.start { [weak self] status in
            self?.groupTerminationFinished(status: status)
        }
    }

    private func processTerminated(status: Int32, waitError: Int32) {
        lock.withLock {
            timeoutWorkItem?.cancel()
            timeoutWorkItem = nil
        }
        lock.withLock { processExit = (status, waitError) }
        startGroupTerminationIfNeeded()
        finishProcessIfReady()
    }

    private func groupTerminationFinished(status: Int32) {
        lock.withLock { groupTerminationStatus = status }
        finishProcessIfReady()
    }

    private func finishProcessIfReady() {
        let readiness = lock.withLock {
            () -> (exit: (status: Int32, waitError: Int32)?, groupStatus: Int32, reason: StopReason?)? in
            guard !didFinish, !isFinalizing, let groupTerminationStatus else { return nil }
            guard groupTerminationStatus != 0 || processExit != nil else { return nil }
            isFinalizing = true
            return (processExit, groupTerminationStatus, stopReason)
        }
        guard let readiness else { return }
        let streams = io.finish(drainRemaining: readiness.groupStatus == 0)
        let result: Result<ProcessResult, any Error>
        if readiness.groupStatus != 0 {
            result = .failure(ProcessRunnerError.launchFailed(
                "Process group teardown failed: \(String(cString: strerror(readiness.groupStatus)))"
            ))
        } else if let reason = readiness.reason {
            result = .failure(error(for: reason))
        } else if let exit = readiness.exit, exit.waitError == 0 {
            result = .success(ProcessResult(
                status: exit.status,
                output: String(decoding: streams.output, as: UTF8.self),
                error: String(decoding: streams.error, as: UTF8.self)
            ))
        } else {
            let waitError = readiness.exit?.waitError ?? ECHILD
            result = .failure(ProcessRunnerError.launchFailed(String(cString: strerror(waitError))))
        }
        let callback = lock.withLock { () -> Completion? in
            guard !didFinish else { return nil }
            didFinish = true
            isFinalizing = false
            defer { completion = nil }
            return completion
        }
        callback?(result)
    }

    private func finish(_ result: Result<ProcessResult, any Error>) {
        let callback = lock.withLock { () -> Completion? in
            guard !didFinish else { return nil }
            didFinish = true
            timeoutWorkItem?.cancel()
            timeoutWorkItem = nil
            defer { completion = nil }
            return completion
        }
        callback?(result)
    }

    private func error(for reason: StopReason) -> ProcessRunnerError {
        switch reason {
        case .timeout: .timedOut
        case .cancelled: .cancelled
        }
    }
}

private final class ProcessExecutionResultBox: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Result<ProcessResult, any Error>?

    func set(_ result: Result<ProcessResult, any Error>) {
        lock.withLock { self.result = result }
    }

    func get() -> Result<ProcessResult, any Error> {
        lock.withLock { result ?? .failure(ProcessRunnerError.cancelled) }
    }
}
