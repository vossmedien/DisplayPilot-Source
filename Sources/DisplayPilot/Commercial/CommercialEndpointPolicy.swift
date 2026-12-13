import Foundation

enum CommercialEndpointPolicyError: Error, Equatable, Sendable {
    case invalidURL
    case httpsRequired
    case invalidHost
    case explicitPortForbidden
    case userInfoForbidden
    case fragmentForbidden
    case queryForbidden
    case basePathForbidden
    case invalidPath
    case crossOriginRedirect
}

struct CommercialEndpointPolicy: Equatable, Sendable {
    let baseURL: URL
    private let host: String

    init(baseURL: URL) throws {
        let components = try Self.validatedComponents(
            for: baseURL,
            allowsPath: false,
            allowsQuery: false
        )
        self.baseURL = baseURL
        self.host = components.host!.lowercased()
    }

    func endpoint(path: String) throws -> URL {
        guard !path.isEmpty,
              !path.hasPrefix("/"),
              !path.contains("\\"),
              !path.split(separator: "/", omittingEmptySubsequences: false).contains(".."),
              !path.lowercased().contains("%2e")
        else { throw CommercialEndpointPolicyError.invalidPath }
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/\(path)"
        guard let url = components.url else { throw CommercialEndpointPolicyError.invalidURL }
        _ = try Self.validatedComponents(for: url, allowsPath: true, allowsQuery: false)
        return url
    }

    func validateResponseURL(_ url: URL) throws {
        let components = try Self.validatedComponents(for: url, allowsPath: true, allowsQuery: true)
        guard components.host?.lowercased() == host else {
            throw CommercialEndpointPolicyError.crossOriginRedirect
        }
    }

    func validateRedirect(from source: URL, to destination: URL) throws {
        try validateResponseURL(source)
        try validateResponseURL(destination)
    }

    static func validateExternalHTTPSURL(_ url: URL) throws {
        _ = try validatedComponents(for: url, allowsPath: true, allowsQuery: true)
    }

    private static func validatedComponents(
        for url: URL,
        allowsPath: Bool,
        allowsQuery: Bool
    ) throws -> URLComponents {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme != nil,
              components.host != nil
        else { throw CommercialEndpointPolicyError.invalidURL }
        guard components.scheme?.lowercased() == "https" else {
            throw CommercialEndpointPolicyError.httpsRequired
        }
        guard components.user == nil, components.password == nil else {
            throw CommercialEndpointPolicyError.userInfoForbidden
        }
        guard components.port == nil else {
            throw CommercialEndpointPolicyError.explicitPortForbidden
        }
        guard components.fragment == nil else {
            throw CommercialEndpointPolicyError.fragmentForbidden
        }
        if !allowsQuery, components.query != nil {
            throw CommercialEndpointPolicyError.queryForbidden
        }
        if !allowsPath, components.path != "" && components.path != "/" {
            throw CommercialEndpointPolicyError.basePathForbidden
        }
        guard let host = components.host,
              isValidDNSHost(host),
              !host.hasSuffix(".")
        else { throw CommercialEndpointPolicyError.invalidHost }
        return components
    }

    private static func isValidDNSHost(_ host: String) -> Bool {
        guard host.contains("."), !host.contains(":"), !isIPv4Address(host) else { return false }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        return labels.allSatisfy { label in
            guard !label.isEmpty,
                  label.count <= 63,
                  label.first != "-",
                  label.last != "-"
            else { return false }
            return label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
    }

    private static func isIPv4Address(_ host: String) -> Bool {
        let pieces = host.split(separator: ".", omittingEmptySubsequences: false)
        guard pieces.count == 4 else { return false }
        return pieces.allSatisfy { piece in
            guard !piece.isEmpty, piece.allSatisfy(\.isNumber), let number = Int(piece) else { return false }
            return (0...255).contains(number)
        }
    }
}

final class CommercialRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let policy: CommercialEndpointPolicy

    init(policy: CommercialEndpointPolicy) {
        self.policy = policy
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard let source = response.url,
              let destination = request.url,
              (try? policy.validateRedirect(from: source, to: destination)) != nil
        else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}
