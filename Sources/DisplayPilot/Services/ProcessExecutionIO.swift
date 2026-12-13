import DisplayPilotPrivateBridge
import Foundation

final class ProcessExecutionIO: @unchecked Sendable {
    private let lock = NSLock()
    private let pipeQueue = DispatchQueue(
        label: "de.vossmedien.DisplayPilot.ProcessExecutionSession.Pipes"
    )
    private var inputHandle: FileHandle?
    private var outputHandle: FileHandle?
    private var errorHandle: FileHandle?
    private var output = Data()
    private var errorOutput = Data()
    private var remainingOutputBytes: Int

    init(maximumOutputBytes: Int) {
        remainingOutputBytes = max(0, maximumOutputBytes)
    }

    func configure(for spawned: DPSpawnedProcess) {
        let input = FileHandle(fileDescriptor: spawned.standard_input_fd, closeOnDealloc: true)
        let output = FileHandle(fileDescriptor: spawned.standard_output_fd, closeOnDealloc: true)
        let error = FileHandle(fileDescriptor: spawned.standard_error_fd, closeOnDealloc: true)
        lock.withLock {
            inputHandle = input
            outputHandle = output
            errorHandle = error
        }
        output.readabilityHandler = { [weak self] in
            self?.consumeAvailableData(from: $0, isError: false)
        }
        error.readabilityHandler = { [weak self] in
            self?.consumeAvailableData(from: $0, isError: true)
        }
    }

    func writeStandardInput(_ standardInput: Data?) {
        let inputHandle = lock.withLock { () -> FileHandle? in
            defer { self.inputHandle = nil }
            return self.inputHandle
        }
        guard let inputHandle else { return }
        guard let standardInput else {
            try? inputHandle.close()
            return
        }
        DispatchQueue.global(qos: .utility).async {
            try? inputHandle.write(contentsOf: standardInput)
            try? inputHandle.close()
        }
    }

    func closeStandardInput() {
        let inputHandle = lock.withLock { () -> FileHandle? in
            defer { self.inputHandle = nil }
            return self.inputHandle
        }
        try? inputHandle?.close()
    }

    func finish(drainRemaining: Bool) -> (output: Data, error: Data) {
        pipeQueue.sync {
            outputHandle?.readabilityHandler = nil
            errorHandle?.readabilityHandler = nil
            if drainRemaining {
                if let outputHandle { append(outputHandle.readDataToEndOfFile(), isError: false) }
                if let errorHandle { append(errorHandle.readDataToEndOfFile(), isError: true) }
            }
            try? outputHandle?.close()
            try? errorHandle?.close()
            self.outputHandle = nil
            self.errorHandle = nil
        }
        return lock.withLock { (output, errorOutput) }
    }

    private func consumeAvailableData(from handle: FileHandle, isError: Bool) {
        pipeQueue.sync { append(handle.availableData, isError: isError) }
    }

    private func append(_ data: Data, isError: Bool) {
        guard !data.isEmpty else { return }
        lock.withLock {
            let acceptedCount = min(data.count, remainingOutputBytes)
            guard acceptedCount > 0 else { return }
            if isError {
                errorOutput.append(data.prefix(acceptedCount))
            } else {
                output.append(data.prefix(acceptedCount))
            }
            remainingOutputBytes -= acceptedCount
        }
    }
}
