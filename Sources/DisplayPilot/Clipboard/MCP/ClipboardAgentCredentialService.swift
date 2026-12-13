import Foundation

/// Fixed GET destination; no model-selected URL, redirect, body or output headers.
final class ClipboardAgentCredentialService: NSObject, URLSessionTaskDelegate, Sendable {
    func check(credential: String, endpoint: String) async throws -> Int {
        guard let url = ClipboardAgentVaultGrant.validatedURL(endpoint),
              !credential.isEmpty, credential.utf8.count <= 8_192,
              credential.unicodeScalars.allSatisfy({ (33...126).contains($0.value) }) else {
            throw ClipboardMCPError.invalidParameters
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 30
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("Bearer \(credential)", forHTTPHeaderField: "Authorization")
        // Streaming avoids buffering an unbounded or secret-echoing response body.
        let (_, response) = try await session.bytes(for: request)
        guard let response = response as? HTTPURLResponse else { throw ClipboardMCPError.unsupportedContent }
        try Task.checkCancellation()
        return response.statusCode
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
