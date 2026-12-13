import Foundation

struct DeviceSyncRelayEndpointPolicy: Sendable {
    let baseURL: URL
    private let commercial: CommercialEndpointPolicy?
    private let allowsLocalHTTP: Bool

    init(baseURL: URL, allowsLocalHTTP: Bool) throws {
        self.baseURL = baseURL
        self.allowsLocalHTTP = allowsLocalHTTP
        if baseURL.scheme?.lowercased() == "https" {
            commercial = try CommercialEndpointPolicy(baseURL: baseURL)
        } else {
            commercial = nil
            guard allowsLocalHTTP,
                  baseURL.scheme?.lowercased() == "http",
                  ["localhost", "127.0.0.1"].contains(baseURL.host?.lowercased() ?? ""),
                  baseURL.user == nil,
                  baseURL.password == nil,
                  baseURL.query == nil,
                  baseURL.fragment == nil,
                  baseURL.path.isEmpty || baseURL.path == "/"
            else { throw CommercialEndpointPolicyError.httpsRequired }
        }
    }

    func endpoint(path: String) throws -> URL {
        if let commercial { return try commercial.endpoint(path: path) }
        guard allowsLocalHTTP, !path.isEmpty, !path.contains(".."), !path.contains("\\") else {
            throw CommercialEndpointPolicyError.invalidPath
        }
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        components?.path = "/\(path)"
        components?.query = nil
        guard let value = components?.url else { throw CommercialEndpointPolicyError.invalidURL }
        return value
    }

    func validatesResponse(_ url: URL) -> Bool {
        if let commercial { return (try? commercial.validateResponseURL(url)) != nil }
        return url.scheme?.lowercased() == baseURL.scheme?.lowercased()
            && url.host?.lowercased() == baseURL.host?.lowercased()
            && url.port == baseURL.port
    }
}

final class DeviceSyncRelayRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let policy: DeviceSyncRelayEndpointPolicy

    init(policy: DeviceSyncRelayEndpointPolicy) { self.policy = policy }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard let source = response.url,
              let destination = request.url,
              policy.validatesResponse(source),
              policy.validatesResponse(destination)
        else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}
