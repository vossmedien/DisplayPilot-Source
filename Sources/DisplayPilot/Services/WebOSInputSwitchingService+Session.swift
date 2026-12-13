import Foundation
import Security

extension WebOSInputSwitchingService {
    func withRegisteredTask<Result>(
        host: String,
        usesSecureWebSocket: Bool,
        clientKey: String?,
        resourceTimeout: TimeInterval,
        operation: (URLSessionWebSocketTask, String?) async throws -> Result
    ) async throws -> Result {
        let cleanedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedHost.isEmpty else {
            throw InputSwitchError.missingLGHost
        }
        guard WebOSTrustPolicy.isAllowedLocalHost(cleanedHost) else {
            throw InputSwitchError.webOSHostNotLocal
        }

        guard let url = webSocketURL(host: cleanedHost, usesSecureWebSocket: usesSecureWebSocket) else {
            throw InputSwitchError.invalidLGHost
        }

        let delegate = WebOSURLSessionDelegate(expectedHost: cleanedHost, trustStore: trustStore)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = resourceTimeout

        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        let task = session.webSocketTask(with: url)
        task.resume()
        defer {
            task.cancel(with: .goingAway, reason: nil)
            session.invalidateAndCancel()
        }

        let registeredClientKey: String?
        do {
            registeredClientKey = try await register(
                with: task,
                clientKey: clientKey?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            )
        } catch {
            throw delegate.consumeFailure() ?? error
        }

        return try await operation(task, registeredClientKey)
    }

    func register(
        with task: URLSessionWebSocketTask,
        clientKey: String?
    ) async throws -> String? {
        var payload: [String: Any] = [
            "pairingType": "PROMPT",
            "forcePairing": false,
            "manifest": webOSManifest()
        ]

        if let clientKey {
            payload["client-key"] = clientKey
        }

        try await sendMessage(
            to: task,
            message: [
                "type": "register",
                "id": "register-\(UUID().uuidString)",
                "payload": payload
            ]
        )

        let deadline = Date().addingTimeInterval(clientKey == nil ? 45 : 15)
        while Date() < deadline {
            let response = try await receiveDictionary(from: task)
            guard let type = response["type"] as? String else {
                throw InputSwitchError.missingWebOSResponse
            }

            if type == "error" {
                throw webOSError(from: response)
            }

            if type == "registered" {
                if let payload = response["payload"] as? [String: Any],
                   let clientKey = payload["client-key"] as? String,
                   !clientKey.isEmpty {
                    return clientKey
                }

                return clientKey
            }

            if type == "response" {
                continue
            }

            throw InputSwitchError.unexpectedWebOSResponse(response.description)
        }

        throw InputSwitchError.missingWebOSResponse
    }

    func webSocketURL(host: String, usesSecureWebSocket: Bool) -> URL? {
        var components = URLComponents()
        components.scheme = usesSecureWebSocket ? "wss" : "ws"
        components.host = host
        components.port = usesSecureWebSocket ? 3001 : 3000
        components.path = "/"
        return components.url
    }

    func webOSManifest() -> [String: Any] {
        WebOSManifest.make()
    }
}

final class WebOSURLSessionDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    private let expectedHost: String
    private let trustStore: any WebOSTrustStoring
    private let lock = NSLock()
    private var failure: InputSwitchError?

    init(expectedHost: String, trustStore: any WebOSTrustStoring) {
        self.expectedHost = WebOSTrustPolicy.normalizedHost(expectedHost)
        self.trustStore = trustStore
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
        else {
            completionHandler(.performDefaultHandling, nil)
            return
        }

        guard WebOSTrustPolicy.normalizedHost(challenge.protectionSpace.host) == expectedHost else {
            reject(.webOSHostNotLocal, completionHandler: completionHandler)
            return
        }
        guard let trust = challenge.protectionSpace.serverTrust,
              let certificateData = leafCertificateData(from: trust)
        else {
            reject(.webOSTrustUnavailable, completionHandler: completionHandler)
            return
        }

        do {
            switch try trustStore.evaluate(host: expectedHost, certificateData: certificateData) {
            case .trustedFirstUse, .trustedExisting:
                completionHandler(.useCredential, URLCredential(trust: trust))
            case .certificateChanged:
                reject(.webOSCertificateChanged, completionHandler: completionHandler)
            }
        } catch WebOSTrustStoreError.invalidHost {
            reject(.webOSHostNotLocal, completionHandler: completionHandler)
        } catch {
            reject(.webOSTrustUnavailable, completionHandler: completionHandler)
        }
    }

    func consumeFailure() -> InputSwitchError? {
        lock.withLock {
            defer { failure = nil }
            return failure
        }
    }

    private func leafCertificateData(from trust: SecTrust) -> Data? {
        guard let certificates = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              let certificate = certificates.first
        else {
            return nil
        }
        return SecCertificateCopyData(certificate) as Data
    }

    private func reject(
        _ error: InputSwitchError,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        lock.withLock { failure = error }
        completionHandler(.cancelAuthenticationChallenge, nil)
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
