import CryptoKit
import Foundation

public enum HubEndpointError: Error, Equatable, Sendable {
    case notAbsolute
    case insecureRemoteEndpoint
    case credentialsNotAllowed
    case queryOrFragmentNotAllowed
    case pathNotAllowed
    case invalidPort
    case foreignURL
    case invalidUploadLocation
}

/// A normalized Hub origin. The v1 Hub API is rooted at the origin, so base
/// paths are deliberately rejected instead of being joined ambiguously.
public struct HubEndpoint: Equatable, Hashable, Sendable, CustomStringConvertible {
    public let baseURL: URL
    public let identifier: String

    public init(_ candidate: URL) throws {
        guard candidate.scheme != nil, candidate.host != nil else {
            throw HubEndpointError.notAbsolute
        }
        guard candidate.user == nil, candidate.password == nil else {
            throw HubEndpointError.credentialsNotAllowed
        }
        guard candidate.query == nil, candidate.fragment == nil else {
            throw HubEndpointError.queryOrFragmentNotAllowed
        }
        guard candidate.path.isEmpty || candidate.path == "/" else {
            throw HubEndpointError.pathNotAllowed
        }
        if let port = candidate.port, !(1 ... 65_535).contains(port) {
            throw HubEndpointError.invalidPort
        }

        let scheme = candidate.scheme?.lowercased()
        let rawHost = candidate.host?.lowercased() ?? ""
        // Foundation may surface an IPv6 URL host with its URI brackets. The
        // URLComponents host setter expects the address itself and adds the
        // brackets when serializing.
        let host = rawHost.hasPrefix("[") && rawHost.hasSuffix("]")
            ? String(rawHost.dropFirst().dropLast())
            : rawHost
        guard scheme == "https" || scheme == "http" && Self.isLoopback(host) else {
            throw HubEndpointError.insecureRemoteEndpoint
        }

        var components = URLComponents()
        components.scheme = scheme
        if host.contains(":") {
            // On Darwin Foundation, setting `host` to an IPv6 literal produces
            // no URL; `percentEncodedHost` must include the URI brackets.
            components.percentEncodedHost = "[\(host)]"
        } else {
            components.host = host
        }
        components.port = candidate.port
        components.path = "/"
        guard let normalized = components.url else {
            throw HubEndpointError.notAbsolute
        }
        self.baseURL = normalized
        self.identifier = Self.sha256(normalized.absoluteString)
    }

    public var description: String { baseURL.absoluteString }

    public func apiURL(path: String, queryItems: [URLQueryItem] = []) throws -> URL {
        guard path.hasPrefix("/"), !path.hasPrefix("//"), !path.contains("\\") else {
            throw HubEndpointError.foreignURL
        }
        let decodedSegments = path.split(separator: "/", omittingEmptySubsequences: true)
        guard !decodedSegments.contains(where: { $0 == "." || $0 == ".." }) else {
            throw HubEndpointError.foreignURL
        }
        var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        components?.path = path
        components?.queryItems = queryItems.isEmpty ? nil : queryItems
        guard let url = components?.url, contains(url) else {
            throw HubEndpointError.foreignURL
        }
        return url
    }

    public func resolveUploadLocation(_ value: String) throws -> URL {
        guard let resolved = URL(string: value, relativeTo: baseURL)?.absoluteURL,
              contains(resolved),
              resolved.user == nil,
              resolved.password == nil,
              resolved.query == nil,
              resolved.fragment == nil,
              Self.isUploadResourcePath(resolved.path)
        else {
            throw HubEndpointError.invalidUploadLocation
        }
        return resolved
    }

    public func contains(_ url: URL) -> Bool {
        guard let lhs = URLComponents(url: baseURL, resolvingAgainstBaseURL: false),
              let rhs = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return false }
        return lhs.scheme?.lowercased() == rhs.scheme?.lowercased()
            && lhs.host?.lowercased() == rhs.host?.lowercased()
            && Self.effectivePort(lhs) == Self.effectivePort(rhs)
    }

    public static func isLoopback(_ host: String) -> Bool {
        let normalized = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if normalized == "localhost" || normalized.hasSuffix(".localhost") || normalized == "::1" {
            return true
        }
        let octets = normalized.split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4,
              octets.allSatisfy({ UInt8($0) != nil }),
              octets.first == "127"
        else { return false }
        return true
    }

    private static func effectivePort(_ components: URLComponents) -> Int? {
        if let port = components.port { return port }
        return switch components.scheme?.lowercased() {
        case "https": 443
        case "http": 80
        default: nil
        }
    }

    private static func isUploadResourcePath(_ path: String) -> Bool {
        let segments = path.split(separator: "/", omittingEmptySubsequences: true)
        guard segments.count == 4,
              segments[0] == "api",
              segments[1] == "v1",
              segments[2] == "uploads"
        else { return false }
        return UUID(uuidString: String(segments[3])) != nil
    }

    private static func sha256(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
