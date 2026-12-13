import Darwin
import DisplayHardwareIPC
import Foundation

final class DisplayHardwareXPCRequestControl: @unchecked Sendable {
    private let lock = NSLock()
    private let request: DisplayHardwareRequest
    private let serviceName: String
    private let deadline: TimeInterval
    private let onWorkerTermination: (@Sendable (Int32) -> Void)?
    private var continuation: CheckedContinuation<DisplayHardwareResponse, Error>?
    private var connection: NSXPCConnection?
    private var timer: DispatchSourceTimer?
    private var workerProcessID: Int32?
    private var isFinished = false

    init(
        request: DisplayHardwareRequest,
        serviceName: String,
        deadline: TimeInterval,
        onWorkerTermination: (@Sendable (Int32) -> Void)?
    ) {
        self.request = request
        self.serviceName = serviceName
        self.deadline = deadline
        self.onWorkerTermination = onWorkerTermination
    }

    func start(_ continuation: CheckedContinuation<DisplayHardwareResponse, Error>) {
        let requestData: Data
        do {
            requestData = try DisplayHardwareIPCCodec.encode(request)
        } catch {
            continuation.resume(throwing: DisplayHardwareTransportError.invalidResponse)
            return
        }

        let connection = NSXPCConnection(serviceName: serviceName)
        connection.remoteObjectInterface = NSXPCInterface(
            with: DisplayHardwareXPCProtocol.self
        )
        connection.invalidationHandler = { [weak self] in
            self?.finish(.failure(.connectionInvalidated), terminateWorker: false)
        }
        connection.interruptionHandler = { [weak self] in
            self?.finish(.failure(.connectionInvalidated), terminateWorker: false)
        }

        lock.lock()
        if isFinished {
            lock.unlock()
            continuation.resume(throwing: DisplayHardwareTransportError.cancelled)
            return
        }
        self.continuation = continuation
        self.connection = connection
        lock.unlock()

        let timer = DispatchSource.makeTimerSource(
            flags: .strict,
            queue: DispatchQueue.global(qos: .userInitiated)
        )
        timer.schedule(
            deadline: .now() + deadline,
            leeway: .milliseconds(5)
        )
        timer.setEventHandler { [weak self] in
            self?.deadlineReached()
        }
        connection.resume()
        timer.resume()
        lock.lock()
        if isFinished {
            lock.unlock()
            timer.cancel()
            return
        }
        self.timer = timer
        lock.unlock()

        guard let proxy = connection.remoteObjectProxyWithErrorHandler({ [weak self] _ in
            self?.finish(.failure(.serviceUnavailable), terminateWorker: false)
        }) as? DisplayHardwareXPCProtocol else {
            finish(.failure(.serviceUnavailable), terminateWorker: false)
            return
        }
        proxy.health { [weak self] processID in
            self?.beginRequest(
                requestData,
                workerProcessID: processID
            )
        }
    }

    func cancel() {
        finish(.failure(.cancelled), terminateWorker: true)
    }

    private func deadlineReached() {
        let hasIdentifiedWorker = lock.withLock { workerProcessID != nil }
        finish(
            .failure(hasIdentifiedWorker ? .timedOut : .serviceUnavailable),
            terminateWorker: hasIdentifiedWorker
        )
    }

    private func receive(_ data: Data) {
        guard let response = try? DisplayHardwareIPCCodec.decode(
            DisplayHardwareResponse.self,
            from: data
        ) else {
            finish(.failure(.invalidResponse), terminateWorker: false)
            return
        }
        guard response.requestID == request.id else {
            finish(.failure(.requestMismatch), terminateWorker: false)
            return
        }
        finish(.success(response), terminateWorker: false)
    }

    private func beginRequest(
        _ requestData: Data,
        workerProcessID: Int32
    ) {
        guard workerProcessID > 1 else {
            finish(.failure(.serviceUnavailable), terminateWorker: false)
            return
        }
        lock.lock()
        guard !isFinished else {
            lock.unlock()
            return
        }
        self.workerProcessID = workerProcessID
        let connection = self.connection
        lock.unlock()
        guard connection?.processIdentifier == workerProcessID else {
            finish(.failure(.serviceUnavailable), terminateWorker: false)
            return
        }
        guard let proxy = connection?.remoteObjectProxyWithErrorHandler({ [weak self] _ in
            self?.finish(.failure(.serviceUnavailable), terminateWorker: false)
        }) as? DisplayHardwareXPCProtocol else {
            finish(.failure(.serviceUnavailable), terminateWorker: false)
            return
        }
        proxy.perform(requestData) { [weak self] data in
            self?.receive(data)
        }
    }

    private func finish(
        _ result: Result<DisplayHardwareResponse, DisplayHardwareTransportError>,
        terminateWorker: Bool
    ) {
        lock.lock()
        guard !isFinished else {
            lock.unlock()
            return
        }
        isFinished = true
        let continuation = self.continuation
        let connection = self.connection
        let timer = self.timer
        let workerProcessID = self.workerProcessID
        self.continuation = nil
        self.connection = nil
        self.timer = nil
        self.workerProcessID = nil
        lock.unlock()

        timer?.cancel()
        connection?.invalidationHandler = nil
        connection?.interruptionHandler = nil
        if terminateWorker, let connection {
            let activeProcessID = connection.processIdentifier
            if let processID = workerProcessID,
               processID > 1,
               processID == activeProcessID {
                DisplayHardwareWorkerRestartGate.shared.markWorkerTerminated(
                    serviceName: serviceName
                )
                onWorkerTermination?(processID)
                _ = Darwin.kill(processID, SIGKILL)
            }
            connection.invalidate()
        } else {
            connection?.invalidate()
        }
        continuation?.resume(with: result.mapError { $0 as Error })
    }
}
