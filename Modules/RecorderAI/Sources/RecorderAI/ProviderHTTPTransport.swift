import Foundation

private final class BoundedAIHTTPDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    typealias Result = Swift.Result<(Data, HTTPURLResponse), Error>

    private let maximumResponseBytes: Int
    private let lock = NSLock()
    private var continuation: CheckedContinuation<(Data, HTTPURLResponse), Error>?
    private var response: HTTPURLResponse?
    private var body = Data()
    private var isFinished = false

    init(maximumResponseBytes: Int) {
        self.maximumResponseBytes = maximumResponseBytes
    }

    func start(
        task: URLSessionTask,
        continuation: CheckedContinuation<(Data, HTTPURLResponse), Error>
    ) {
        lock.lock()
        guard !isFinished else {
            lock.unlock()
            continuation.resume(throwing: RecorderAIError.malformedProviderResponse)
            return
        }
        self.continuation = continuation
        lock.unlock()
        task.resume()
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        guard let response = response as? HTTPURLResponse,
              response.expectedContentLength <= Int64(maximumResponseBytes)
                || response.expectedContentLength < 0
        else {
            completionHandler(.cancel)
            finish(.failure(RecorderAIError.malformedProviderResponse))
            return
        }

        lock.lock()
        self.response = response
        if response.expectedContentLength > 0 {
            body.reserveCapacity(Int(response.expectedContentLength))
        }
        lock.unlock()
        completionHandler(.allow)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive data: Data
    ) {
        lock.lock()
        let exceedsLimit = data.count > maximumResponseBytes - body.count
        if !exceedsLimit { body.append(data) }
        lock.unlock()
        guard exceedsLimit else { return }
        dataTask.cancel()
        finish(.failure(RecorderAIError.malformedProviderResponse))
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        if let error {
            finish(.failure(error))
            return
        }
        lock.lock()
        let response = response
        let body = body
        lock.unlock()
        guard let response else {
            finish(.failure(RecorderAIError.malformedProviderResponse))
            return
        }
        finish(.success((body, response)))
    }

    private func finish(_ result: Result) {
        lock.lock()
        guard !isFinished else {
            lock.unlock()
            return
        }
        isFinished = true
        let continuation = continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(with: result)
    }
}

private final class AIHTTPTaskCancellationHandle: @unchecked Sendable {
    private let task: URLSessionTask

    init(task: URLSessionTask) {
        self.task = task
    }

    func cancel() {
        task.cancel()
    }
}

public struct SensitiveString: @unchecked Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    private let storage: String

    public init(_ value: String) throws {
        guard !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw RecorderAIError.authenticationFailed
        }
        storage = value
    }

    public var description: String { "<redacted>" }
    public var debugDescription: String { "SensitiveString(<redacted>)" }

    func withValue<T>(_ body: (String) async throws -> T) async rethrows -> T {
        try await body(storage)
    }
}

public protocol AISecretProviding: Sendable {
    func secret(for reference: KeychainSecretReference) async throws -> SensitiveString
}

public enum AIHTTPRequestBody: @unchecked Sendable {
    case none
    case data(Data)
    case file(URL)
}

public struct AIHTTPRequest: @unchecked Sendable, CustomStringConvertible {
    public var url: URL
    public var method: String
    public var headers: [String: String]
    public var body: AIHTTPRequestBody

    public init(
        url: URL,
        method: String,
        headers: [String: String],
        body: AIHTTPRequestBody
    ) {
        self.url = url
        self.method = method
        self.headers = headers
        self.body = body
    }

    public var description: String {
        "AIHTTPRequest(method: \(method), url: \(url.absoluteString), headers: <redacted>)"
    }
}

public struct AIHTTPResponse: Sendable {
    public var statusCode: Int
    public var headers: [String: String]
    public var body: Data

    public init(statusCode: Int, headers: [String: String] = [:], body: Data) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
    }
}

public protocol AIHTTPTransport: Sendable {
    func send(_ request: AIHTTPRequest) async throws -> AIHTTPResponse
}

public actor URLSessionAIHTTPTransport: AIHTTPTransport {
    private let maximumResponseBytes: Int
    private let timeoutIntervalForRequest: TimeInterval
    private let timeoutIntervalForResource: TimeInterval

    public init(
        maximumResponseBytes: Int = 8 * 1_024 * 1_024,
        timeoutIntervalForRequest: TimeInterval = 120,
        timeoutIntervalForResource: TimeInterval = 600
    ) {
        self.maximumResponseBytes = max(maximumResponseBytes, 1)
        self.timeoutIntervalForRequest = max(timeoutIntervalForRequest, 1)
        self.timeoutIntervalForResource = max(timeoutIntervalForResource, 1)
    }

    public func send(_ request: AIHTTPRequest) async throws -> AIHTTPResponse {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method
        for (name, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }

        let delegate = BoundedAIHTTPDelegate(maximumResponseBytes: maximumResponseBytes)
        let session = URLSession(
            configuration: sessionConfiguration(),
            delegate: delegate,
            delegateQueue: nil
        )
        defer { session.finishTasksAndInvalidate() }

        let task: URLSessionTask
        switch request.body {
        case .none:
            task = session.dataTask(with: urlRequest)
        case .data(let body):
            urlRequest.httpBody = body
            task = session.dataTask(with: urlRequest)
        case .file(let fileURL):
            task = session.uploadTask(with: urlRequest, fromFile: fileURL)
        }
        let cancellationHandle = AIHTTPTaskCancellationHandle(task: task)
        let result: (Data, HTTPURLResponse)
        do {
            result = try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    delegate.start(task: task, continuation: continuation)
                }
            } onCancel: {
                cancellationHandle.cancel()
            }
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw error
        }
        let response = result.1
        let headers = response.allHeaderFields.reduce(into: [String: String]()) { result, pair in
            guard let key = pair.key as? String, let value = pair.value as? String else { return }
            result[key.lowercased()] = value
        }
        return AIHTTPResponse(statusCode: response.statusCode, headers: headers, body: result.0)
    }

    private func sessionConfiguration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = timeoutIntervalForRequest
        configuration.timeoutIntervalForResource = timeoutIntervalForResource
        return configuration
    }
}

enum AIHTTPResponsePolicy {
    static func requireSuccess(_ response: AIHTTPResponse) throws {
        switch response.statusCode {
        case 200..<300:
            return
        case 401, 403:
            throw RecorderAIError.authenticationFailed
        case 404:
            throw RecorderAIError.modelUnavailable
        default:
            throw RecorderAIError.providerFailure(statusCode: response.statusCode)
        }
    }
}
