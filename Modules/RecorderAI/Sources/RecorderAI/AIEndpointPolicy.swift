import Foundation

public enum AIEndpointPolicy {
    private static let loopbackHosts: Set<String> = ["localhost", "127.0.0.1", "::1"]

    public static func validatedBaseURL(_ value: URL) throws -> URL {
        guard var components = URLComponents(url: value, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased(),
              !host.isEmpty,
              components.user == nil,
              components.password == nil,
              components.query == nil,
              components.fragment == nil
        else { throw RecorderAIError.invalidEndpoint("Endpoint must be an absolute URL without credentials, query, or fragment") }

        if scheme == "https" {
            // Accepted for local and remote endpoints.
        } else if scheme == "http", loopbackHosts.contains(host) {
            // Plain HTTP is permitted only for a literal loopback destination.
        } else {
            throw RecorderAIError.invalidEndpoint("HTTPS is required outside loopback")
        }

        components.scheme = scheme
        components.host = host
        components.path = components.path.replacingOccurrences(of: #"/+$"#, with: "", options: .regularExpression)
        guard let normalized = components.url else {
            throw RecorderAIError.invalidEndpoint("Endpoint could not be normalized")
        }
        return normalized
    }

    public static func endpoint(baseURL: URL, path: String) throws -> URL {
        let base = try validatedBaseURL(baseURL)
        let relative = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !relative.isEmpty,
              !relative.split(separator: "/").contains(".."),
              var components = URLComponents(url: base, resolvingAgainstBaseURL: false)
        else { throw RecorderAIError.invalidEndpoint("Invalid provider path") }
        components.path += "/" + relative
        guard let result = components.url else {
            throw RecorderAIError.invalidEndpoint("Invalid provider endpoint")
        }
        return result
    }
}
