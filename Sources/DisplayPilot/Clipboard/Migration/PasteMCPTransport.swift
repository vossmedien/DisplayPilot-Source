import Foundation

enum PasteMCPProtocol {
    static let version = "2025-11-25"
    static let maximumResponseBytes = 16 * 1_024 * 1_024
}

struct PasteMCPHTTPResponse: Sendable {
    var data: Data
    var statusCode: Int
    var sessionIdentifier: String?
}

protocol PasteMCPTransporting: Sendable {
    func send(
        _ body: Data,
        to connection: PasteMCPConnection,
        sessionIdentifier: String?
    ) async throws -> PasteMCPHTTPResponse
}

final class PasteMCPHTTPTransport: PasteMCPTransporting, @unchecked Sendable {
    private let session: URLSession
    private let requestTimeout: Duration

    init(session: URLSession? = nil, requestTimeout: Duration = .seconds(4)) {
        self.requestTimeout = requestTimeout
        if let session {
            self.session = session
            return
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 4
        configuration.timeoutIntervalForResource = 5
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        self.session = URLSession(
            configuration: configuration,
            delegate: PasteMCPRedirectRejectingDelegate(),
            delegateQueue: nil
        )
    }

    func send(
        _ body: Data,
        to connection: PasteMCPConnection,
        sessionIdentifier: String?
    ) async throws -> PasteMCPHTTPResponse {
        var request = URLRequest(url: connection.serverURL)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(connection.bearerToken)", forHTTPHeaderField: "Authorization")
        request.setValue(PasteMCPProtocol.version, forHTTPHeaderField: "MCP-Protocol-Version")
        if let sessionIdentifier {
            request.setValue(sessionIdentifier, forHTTPHeaderField: "Mcp-Session-Id")
        }
        do {
            let loadResult = try await load(request)
            let data = loadResult.data
            let response = loadResult.response
            guard let response = response as? HTTPURLResponse else {
                throw PastePinboardMigrationError.invalidResponse
            }
            if response.statusCode == 401 || response.statusCode == 403 {
                throw PastePinboardMigrationError.unauthorized
            }
            guard (200...299).contains(response.statusCode),
                  data.count <= PasteMCPProtocol.maximumResponseBytes
            else {
                throw PastePinboardMigrationError.invalidResponse
            }
            return PasteMCPHTTPResponse(
                data: data,
                statusCode: response.statusCode,
                sessionIdentifier: response.value(forHTTPHeaderField: "Mcp-Session-Id")
            )
        } catch let error as PastePinboardMigrationError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw PastePinboardMigrationError.serverUnavailable
        }
    }

    private func load(_ request: URLRequest) async throws -> PasteMCPURLLoadResult {
        try await PasteMCPRequestRace().load(
            request,
            using: session,
            timeout: requestTimeout
        )
    }
}

private struct PasteMCPURLLoadResult: @unchecked Sendable {
    var data: Data
    var response: URLResponse
}

private final class PasteMCPRequestRace: @unchecked Sendable {
    private enum CompletionSource {
        case network
        case deadline
        case cancellation
    }

    private let lock = NSLock()
    private var continuation: CheckedContinuation<PasteMCPURLLoadResult, Error>?
    private var dataTask: URLSessionDataTask?
    private var deadlineTask: Task<Void, Never>?
    private var wasCancelled = false

    func load(
        _ request: URLRequest,
        using session: URLSession,
        timeout: Duration
    ) async throws -> PasteMCPURLLoadResult {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                start(request, using: session, timeout: timeout, continuation: continuation)
            }
        } onCancel: {
            cancel()
        }
    }

    private func start(
        _ request: URLRequest,
        using session: URLSession,
        timeout: Duration,
        continuation: CheckedContinuation<PasteMCPURLLoadResult, Error>
    ) {
        lock.lock()
        if wasCancelled {
            lock.unlock()
            continuation.resume(throwing: CancellationError())
            return
        }
        self.continuation = continuation
        let dataTask = session.dataTask(with: request) { [weak self] data, response, error in
            guard let self else { return }
            if let error {
                finish(.failure(error), source: .network)
            } else if let data, let response {
                finish(.success(PasteMCPURLLoadResult(data: data, response: response)), source: .network)
            } else {
                finish(.failure(PastePinboardMigrationError.invalidResponse), source: .network)
            }
        }
        self.dataTask = dataTask
        deadlineTask = Task { [weak self] in
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            self?.finish(.failure(PastePinboardMigrationError.serverUnavailable), source: .deadline)
        }
        lock.unlock()
        dataTask.resume()
    }

    private func cancel() {
        lock.lock()
        wasCancelled = true
        let hasContinuation = continuation != nil
        lock.unlock()
        if hasContinuation {
            finish(.failure(CancellationError()), source: .cancellation)
        }
    }

    private func finish(
        _ result: Result<PasteMCPURLLoadResult, Error>,
        source: CompletionSource
    ) {
        lock.lock()
        guard let continuation else {
            lock.unlock()
            return
        }
        self.continuation = nil
        let dataTask = self.dataTask
        let deadlineTask = self.deadlineTask
        self.dataTask = nil
        self.deadlineTask = nil
        lock.unlock()

        if source != .network { dataTask?.cancel() }
        if source != .deadline { deadlineTask?.cancel() }
        continuation.resume(with: result)
    }
}

private final class PasteMCPRedirectRejectingDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
