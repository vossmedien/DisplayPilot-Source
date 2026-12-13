import Foundation

public enum HubHTTPMethod: String, Equatable, Sendable {
    case get = "GET"
    case head = "HEAD"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"
    case options = "OPTIONS"
}

public struct HubHTTPRequest: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let method: HubHTTPMethod
    public let url: URL
    public let headers: [String: String]
    public let body: Data?
    public let maximumResponseBytes: Int

    public init(
        method: HubHTTPMethod,
        url: URL,
        headers: [String: String] = [:],
        body: Data? = nil,
        maximumResponseBytes: Int = 4 * 1_024 * 1_024
    ) {
        precondition(maximumResponseBytes >= 0)
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
        self.maximumResponseBytes = maximumResponseBytes
    }

    public var description: String {
        "HubHTTPRequest(method: \(method.rawValue), origin: \(url.scheme ?? "?")://\(url.host ?? "?"), path: <redacted>, headers: <redacted>, bodyBytes: \(body?.count ?? 0))"
    }

    public var debugDescription: String { description }
}

public struct HubHTTPResponse: Equatable, Sendable {
    public let statusCode: Int
    public let headers: [String: String]
    public let body: Data

    public init(statusCode: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.statusCode = statusCode
        self.headers = Dictionary(uniqueKeysWithValues: headers.map { ($0.key.lowercased(), $0.value) })
        self.body = body
    }

    public func header(_ name: String) -> String? { headers[name.lowercased()] }
}

public enum HubTransportError: Error, Equatable, Sendable {
    case cancelled
    case timeout
    case networkUnavailable
    case redirectRejected
    case responseTooLarge(limit: Int)
    case invalidResponse
    case tlsFailure
}

public protocol HubHTTPTransport: Sendable {
    func execute(_ request: HubHTTPRequest) async throws -> HubHTTPResponse
}

public struct HubServerError: Error, Equatable, Sendable {
    public let statusCode: Int
    public let code: String
    public let currentETag: String?
    public let retryAfter: TimeInterval?

    public init(statusCode: Int, code: String, currentETag: String? = nil, retryAfter: TimeInterval? = nil) {
        self.statusCode = statusCode
        self.code = code
        self.currentETag = currentETag
        self.retryAfter = retryAfter
    }
}

public enum HubClientError: Error, Equatable, Sendable {
    case secret(HubSecretError)
    case server(HubServerError)
    case transport(HubTransportError)
    case invalidResponse
    case invalidETag
    case invalidModel(String)
}

public protocol HubSleeper: Sendable {
    func sleep(milliseconds: Int) async throws
}

public struct SystemHubSleeper: HubSleeper {
    public init() {}

    public func sleep(milliseconds: Int) async throws {
        try await Task.sleep(for: .milliseconds(milliseconds))
    }
}

public struct HubRetryPolicy: Equatable, Sendable {
    public let maximumAttempts: Int
    public let initialDelayMilliseconds: Int
    public let maximumDelayMilliseconds: Int

    public init(
        maximumAttempts: Int = 3,
        initialDelayMilliseconds: Int = 250,
        maximumDelayMilliseconds: Int = 2_000
    ) {
        precondition(maximumAttempts >= 1 && maximumAttempts <= 8)
        precondition(initialDelayMilliseconds >= 0)
        precondition(maximumDelayMilliseconds >= initialDelayMilliseconds)
        self.maximumAttempts = maximumAttempts
        self.initialDelayMilliseconds = initialDelayMilliseconds
        self.maximumDelayMilliseconds = maximumDelayMilliseconds
    }

    public func delay(beforeAttempt attempt: Int) -> Int {
        guard attempt > 1 else { return 0 }
        let exponent = min(attempt - 2, 20)
        let multiplier = 1 << exponent
        return min(initialDelayMilliseconds * multiplier, maximumDelayMilliseconds)
    }
}
