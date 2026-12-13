import Foundation

public final class URLSessionHubTransport: HubHTTPTransport, @unchecked Sendable {
    private let redirectDelegate: RejectingRedirectDelegate
    private let session: URLSession

    public init(configuration: URLSessionConfiguration = .ephemeral) {
        let configuration = configuration.copy() as? URLSessionConfiguration ?? .ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.urlCache = nil
        configuration.httpAdditionalHeaders = nil
        configuration.timeoutIntervalForRequest = min(max(configuration.timeoutIntervalForRequest, 1), 120)
        configuration.timeoutIntervalForResource = min(max(configuration.timeoutIntervalForResource, 1), 300)
        let delegate = RejectingRedirectDelegate()
        self.redirectDelegate = delegate
        self.session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    public func execute(_ request: HubHTTPRequest) async throws -> HubHTTPResponse {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method.rawValue
        urlRequest.httpBody = request.body
        urlRequest.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        for (name, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }

        do {
            let (bytes, rawResponse) = try await session.bytes(for: urlRequest)
            guard let response = rawResponse as? HTTPURLResponse else {
                throw HubTransportError.invalidResponse
            }
            if (300 ... 399).contains(response.statusCode) {
                throw HubTransportError.redirectRejected
            }
            var body = Data()
            if request.maximumResponseBytes > 0 {
                body.reserveCapacity(min(response.expectedContentLength > 0 ? Int(response.expectedContentLength) : 0, request.maximumResponseBytes))
            }
            for try await byte in bytes {
                guard body.count < request.maximumResponseBytes else {
                    throw HubTransportError.responseTooLarge(limit: request.maximumResponseBytes)
                }
                body.append(byte)
            }
            let headers = response.allHeaderFields.reduce(into: [String: String]()) { result, entry in
                result[String(describing: entry.key)] = String(describing: entry.value)
            }
            return HubHTTPResponse(statusCode: response.statusCode, headers: headers, body: body)
        } catch let error as HubTransportError {
            throw error
        } catch is CancellationError {
            throw HubTransportError.cancelled
        } catch let error as URLError {
            switch error.code {
            case .cancelled:
                throw HubTransportError.cancelled
            case .timedOut:
                throw HubTransportError.timeout
            case .secureConnectionFailed,
                 .serverCertificateHasBadDate,
                 .serverCertificateUntrusted,
                 .serverCertificateHasUnknownRoot,
                 .clientCertificateRejected,
                 .clientCertificateRequired:
                throw HubTransportError.tlsFailure
            case .cannotFindHost,
                 .cannotConnectToHost,
                 .dnsLookupFailed,
                 .networkConnectionLost,
                 .notConnectedToInternet,
                 .internationalRoamingOff,
                 .dataNotAllowed:
                throw HubTransportError.networkUnavailable
            default:
                throw HubTransportError.invalidResponse
            }
        } catch {
            throw HubTransportError.invalidResponse
        }
    }
}

private final class RejectingRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
