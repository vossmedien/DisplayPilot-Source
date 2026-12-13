import Foundation

public struct HubAPIClient: Sendable {
    public let endpoint: HubEndpoint
    private let executor: HubRequestExecutor
    private let clock: any HubClock

    public init(
        endpoint: HubEndpoint,
        transport: any HubHTTPTransport,
        secretStore: any HubSecretStore,
        adminAuthorizer: any HubAdminAuthorizing = UnavailableHubAdminAuthorizer(),
        retryPolicy: HubRetryPolicy = HubRetryPolicy(),
        clock: any HubClock = SystemHubClock(),
        sleeper: any HubSleeper = SystemHubSleeper()
    ) {
        self.endpoint = endpoint
        self.clock = clock
        self.executor = HubRequestExecutor(
            endpoint: endpoint,
            transport: transport,
            secretStore: secretStore,
            adminAuthorizer: adminAuthorizer,
            retryPolicy: retryPolicy,
            sleeper: sleeper
        )
    }

    public func liveStatus() async throws -> HubLiveStatus {
        try await get("/health/live", scope: .publicEndpoint)
    }

    public func readiness() async throws -> HubPublicReadiness {
        let response = try await executor.send(
            HubHTTPRequest(method: .get, url: endpoint.apiURL(path: "/health/ready")),
            scope: .publicEndpoint,
            // HTTP 503 is the documented structured "not ready" result for
            // this endpoint, not an ambiguous transport failure to hide with
            // retries.
            retry: .never
        )
        guard response.statusCode == 200 || response.statusCode == 503 else {
            throw HubClientError.server(HubRequestExecutor.serverError(response))
        }
        return try decode(HubPublicReadiness.self, from: response.body)
    }

    public func version() async throws -> HubVersion {
        try await get("/api/v1/version", scope: .publicEndpoint)
    }

    public func systemStatus() async throws -> HubSystemStatus {
        try await get("/api/v1/system/status", scope: .publicEndpoint)
    }

    public func activationStatus() async throws -> HubActivationStatus {
        try await get("/api/v1/activation", scope: .adminRead)
    }

    /// Exchanges a one-time code and atomically rotates the device token in the
    /// injected secret store. The response is parsed manually so raw token
    /// material never enters a Codable model.
    public func pair(
        code: HubPairingCode,
        deviceIdentifier: UUID,
        displayName: String,
        appBuild: String
    ) async throws -> HubPairingResult {
        guard (1 ... 100).contains(displayName.count), (1 ... 64).contains(appBuild.count) else {
            throw HubClientError.invalidModel("pairing_device_invalid")
        }
        var payloadObject: [String: Any] = [
            "code": code.requestValue,
            "deviceIdentifier": deviceIdentifier.uuidString.lowercased(),
            "displayName": displayName,
            "appBuild": appBuild
        ]
        if let existing = try await executor.secretStore.loadDeviceCredential(
            endpointID: endpoint.identifier
        ) {
            existing.token.withUnsafeSecretValue {
                payloadObject["existingDeviceToken"] = $0
            }
        }
        let payload = try JSONSerialization.data(withJSONObject: payloadObject, options: [.sortedKeys])
        let response = try await executor.send(
            HubHTTPRequest(
                method: .post,
                url: endpoint.apiURL(path: "/api/v1/pairing/exchange"),
                headers: ["Accept": "application/json", "Content-Type": "application/json"],
                body: payload
            ),
            scope: .publicEndpoint,
            retry: .never
        )
        try require(response, status: 200)
        let parsed = try PairingResponseParser.parse(response.body)
        let credential = HubDeviceCredential(token: parsed.token)
        try await executor.secretStore.replaceDeviceCredential(credential, endpointID: endpoint.identifier)
        return HubPairingResult(device: parsed.device)
    }

    /// Proves that the Keychain credential is still accepted by this Hub.
    /// Merely finding a local token is not sufficient because an administrator
    /// can revoke the corresponding device at any time.
    public func currentDevice() async throws -> HubDevice {
        struct Response: Decodable { let device: HubDevice }
        return try await get(
            "/api/v1/devices/self",
            scope: .device,
            as: Response.self
        ).device
    }

    public func forgetDeviceCredential() async throws {
        try await executor.secretStore.removeDeviceCredential(endpointID: endpoint.identifier)
    }

    public func listVideos(offset: Int = 0, limit: Int = 24, trash: Bool = false) async throws -> HubVideoPage {
        guard offset >= 0, (1 ... 100).contains(limit) else {
            throw HubClientError.invalidModel("pagination_invalid")
        }
        let url = try endpoint.apiURL(path: "/api/v1/videos", queryItems: [
            URLQueryItem(name: "offset", value: String(offset)),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "trash", value: String(trash))
        ])
        return try await get(url: url, scope: .adminRead)
    }

    public func search(_ query: String, limit: Int = 50) async throws -> [HubSearchResult] {
        let normalized = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (2 ... 200).contains(normalized.count), (1 ... 100).contains(limit) else {
            throw HubClientError.invalidModel("search_query_invalid")
        }
        struct SearchResponse: Decodable { let results: [HubSearchResult] }
        let url = try endpoint.apiURL(path: "/api/v1/search", queryItems: [
            URLQueryItem(name: "q", value: normalized),
            URLQueryItem(name: "limit", value: String(limit))
        ])
        return try await get(url: url, scope: .adminRead, as: SearchResponse.self).results
    }

    public func video(_ videoID: UUID) async throws -> HubVersioned<HubVideoDetail> {
        let response = try await executor.send(
            HubHTTPRequest(
                method: .get,
                url: endpoint.apiURL(path: "/api/v1/videos/\(videoID.uuidString.lowercased())"),
                headers: ["Accept": "application/json"]
            ),
            scope: .adminRead,
            retry: .idempotent
        )
        try require(response, status: 200)
        return HubVersioned(value: try decode(HubVideoDetail.self, from: response.body), etag: try etag(from: response))
    }

    public func revisions(videoID: UUID) async throws -> [HubVideoRevision] {
        struct RevisionResponse: Decodable { let revisions: [HubVideoRevision] }
        return try await get(
            "/api/v1/videos/\(videoID.uuidString.lowercased())/revisions",
            scope: .adminRead,
            as: RevisionResponse.self
        ).revisions
    }

    public func updateMetadata(
        videoID: UUID,
        expectedETag: HubETag,
        patch: HubVideoMetadataPatch
    ) async throws -> HubVersioned<HubVideoDetail> {
        try await mutateVideo(
            method: .patch,
            path: "/api/v1/videos/\(videoID.uuidString.lowercased())/metadata",
            expectedETag: expectedETag,
            body: HubJSON.encoder().encode(patch)
        )
    }

    public func replaceTranscript(
        videoID: UUID,
        expectedETag: HubETag,
        segments: [HubTranscriptSegment]
    ) async throws -> HubVersioned<HubVideoDetail> {
        try validateTranscript(segments)
        struct Body: Encodable { let segments: [HubTranscriptSegment] }
        return try await mutateVideo(
            method: .put,
            path: "/api/v1/videos/\(videoID.uuidString.lowercased())/transcript",
            expectedETag: expectedETag,
            body: HubJSON.encoder().encode(Body(segments: segments))
        )
    }

    public func replaceChapters(
        videoID: UUID,
        expectedETag: HubETag,
        chapters: [HubChapterMarker]
    ) async throws -> HubVersioned<HubVideoDetail> {
        try validateChapters(chapters)
        struct Body: Encodable { let chapters: [HubChapterMarker] }
        return try await mutateVideo(
            method: .put,
            path: "/api/v1/videos/\(videoID.uuidString.lowercased())/chapters",
            expectedETag: expectedETag,
            body: HubJSON.encoder().encode(Body(chapters: chapters))
        )
    }

    public func moveToTrash(videoID: UUID, expectedETag: HubETag) async throws -> HubVersioned<HubVideoDetail> {
        try await mutateVideo(
            method: .delete,
            path: "/api/v1/videos/\(videoID.uuidString.lowercased())",
            expectedETag: expectedETag,
            body: nil
        )
    }

    public func restore(videoID: UUID, expectedETag: HubETag) async throws -> HubVersioned<HubVideoDetail> {
        try await mutateVideo(
            method: .post,
            path: "/api/v1/trash/\(videoID.uuidString.lowercased())/restore",
            expectedETag: expectedETag,
            body: nil
        )
    }

    public func permanentlyDelete(videoID: UUID, expectedETag: HubETag) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["confirmVideoID": videoID.uuidString.lowercased()])
        let response = try await executor.send(
            HubHTTPRequest(
                method: .delete,
                url: endpoint.apiURL(path: "/api/v1/trash/\(videoID.uuidString.lowercased())"),
                headers: [
                    "Accept": "application/json",
                    "Content-Type": "application/json",
                    "If-Match": expectedETag.rawValue
                ],
                body: body
            ),
            scope: .adminWrite,
            retry: .never
        )
        try require(response, status: 204)
    }

    public func listShares(videoID: UUID) async throws -> [HubShare] {
        struct ShareResponse: Decodable { let shares: [HubShare] }
        return try await get(
            "/api/v1/videos/\(videoID.uuidString.lowercased())/shares",
            scope: .adminRead,
            as: ShareResponse.self
        ).shares
    }

    public func createShare(
        videoID: UUID,
        password: HubSecretPassword? = nil,
        expiresAt: Date? = nil
    ) async throws -> HubCreatedShare {
        if let expiresAt, expiresAt <= clock.now() {
            throw HubClientError.invalidModel("share_expiry_invalid")
        }
        var object: [String: Any] = [:]
        if let password { object["password"] = password.requestValue }
        if let expiresAt { object["expiresAt"] = HubJSON.formatDate(expiresAt) }
        let response = try await executor.send(
            HubHTTPRequest(
                method: .post,
                url: endpoint.apiURL(path: "/api/v1/videos/\(videoID.uuidString.lowercased())/shares"),
                headers: ["Accept": "application/json", "Content-Type": "application/json"],
                body: try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
            ),
            scope: .adminWrite,
            retry: .never
        )
        try require(response, status: 201)
        return try CreatedShareParser.parse(response.body)
    }

    public func revokeShare(_ shareID: UUID) async throws {
        let response = try await executor.send(
            HubHTTPRequest(
                method: .delete,
                url: endpoint.apiURL(path: "/api/v1/shares/\(shareID.uuidString.lowercased())"),
                headers: ["Accept": "application/json"]
            ),
            scope: .adminWrite,
            retry: .never
        )
        try require(response, status: 204)
    }

    private func get<Value: Decodable>(_ path: String, scope: HubAuthorizationScope, as: Value.Type = Value.self) async throws -> Value {
        try await get(url: endpoint.apiURL(path: path), scope: scope, as: Value.self)
    }

    private func get<Value: Decodable>(url: URL, scope: HubAuthorizationScope, as: Value.Type = Value.self) async throws -> Value {
        let response = try await executor.send(
            HubHTTPRequest(method: .get, url: url, headers: ["Accept": "application/json"]),
            scope: scope,
            retry: .idempotent
        )
        try require(response, status: 200)
        return try decode(Value.self, from: response.body)
    }

    private func mutateVideo(
        method: HubHTTPMethod,
        path: String,
        expectedETag: HubETag,
        body: Data?
    ) async throws -> HubVersioned<HubVideoDetail> {
        var headers = ["Accept": "application/json", "If-Match": expectedETag.rawValue]
        if body != nil { headers["Content-Type"] = "application/json" }
        let response = try await executor.send(
            HubHTTPRequest(method: method, url: endpoint.apiURL(path: path), headers: headers, body: body),
            scope: .adminWrite,
            retry: .never
        )
        try require(response, status: 200)
        return HubVersioned(value: try decode(HubVideoDetail.self, from: response.body), etag: try etag(from: response))
    }

    private func require(_ response: HubHTTPResponse, status: Int) throws {
        guard response.statusCode == status else {
            throw HubClientError.server(HubRequestExecutor.serverError(response))
        }
    }

    private func etag(from response: HubHTTPResponse) throws -> HubETag {
        guard let value = response.header("etag"), let etag = HubETag(rawValue: value) else {
            throw HubClientError.invalidETag
        }
        return etag
    }

    private func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        do { return try HubJSON.decoder().decode(type, from: data) }
        catch { throw HubClientError.invalidResponse }
    }
}

internal enum HubRetrySafety: Sendable {
    case never
    case idempotent
}

internal struct HubRequestExecutor: Sendable {
    let endpoint: HubEndpoint
    let transport: any HubHTTPTransport
    let secretStore: any HubSecretStore
    let adminAuthorizer: any HubAdminAuthorizing
    let retryPolicy: HubRetryPolicy
    let sleeper: any HubSleeper

    func send(
        _ original: HubHTTPRequest,
        scope: HubAuthorizationScope,
        retry: HubRetrySafety
    ) async throws -> HubHTTPResponse {
        var headers = original.headers
        let authorization = try await authorizationHeaders(scope)
        for (name, value) in authorization {
            guard Self.validHeaderName(name), Self.validHeaderValue(value), headers[name] == nil else {
                throw HubClientError.invalidResponse
            }
            headers[name] = value
        }
        let request = HubHTTPRequest(
            method: original.method,
            url: original.url,
            headers: headers,
            body: original.body,
            maximumResponseBytes: original.maximumResponseBytes
        )

        for attempt in 1 ... retryPolicy.maximumAttempts {
            do {
                let response = try await transport.execute(request)
                // A device 401 is the Hub's authoritative revocation signal.
                // Forget the durable token so subsequent requests fail closed
                // instead of repeatedly presenting a known-invalid secret.
                if scope == .device, response.statusCode == 401 {
                    try? await secretStore.removeDeviceCredential(endpointID: endpoint.identifier)
                }
                if retry == .idempotent,
                   attempt < retryPolicy.maximumAttempts,
                   response.statusCode == 429 || (500 ... 599).contains(response.statusCode) {
                    try await wait(beforeAttempt: attempt + 1, response: response)
                    continue
                }
                return response
            } catch let error as HubTransportError {
                guard retry == .idempotent,
                      attempt < retryPolicy.maximumAttempts,
                      error == .timeout || error == .networkUnavailable
                else { throw HubClientError.transport(error) }
                try await wait(beforeAttempt: attempt + 1, response: nil)
            } catch is CancellationError {
                throw HubClientError.transport(.cancelled)
            }
        }
        throw HubClientError.transport(.networkUnavailable)
    }

    static func serverError(_ response: HubHTTPResponse) -> HubServerError {
        struct ErrorBody: Decodable { let error: String? }
        let code = (try? JSONDecoder().decode(ErrorBody.self, from: response.body).error)
            ?? "http_\(response.statusCode)"
        return HubServerError(
            statusCode: response.statusCode,
            code: code,
            currentETag: response.header("etag"),
            retryAfter: response.header("retry-after").flatMap(TimeInterval.init)
        )
    }

    private func authorizationHeaders(_ scope: HubAuthorizationScope) async throws -> [String: String] {
        do {
            switch scope {
            case .publicEndpoint:
                return [:]
            case .device:
                guard let credential = try await secretStore.loadDeviceCredential(endpointID: endpoint.identifier) else {
                    throw HubSecretError.credentialMissing
                }
                return ["Authorization": credential.authorizationHeader]
            case .adminRead:
                return try await adminAuthorizer.headers(for: endpoint, write: false)
            case .adminWrite:
                return try await adminAuthorizer.headers(for: endpoint, write: true)
            }
        } catch let error as HubSecretError {
            throw HubClientError.secret(error)
        }
    }

    private func wait(beforeAttempt attempt: Int, response: HubHTTPResponse?) async throws {
        let retryAfter = response?.header("retry-after").flatMap(Int.init).map { min(max($0 * 1_000, 0), 60_000) }
        do { try await sleeper.sleep(milliseconds: retryAfter ?? retryPolicy.delay(beforeAttempt: attempt)) }
        catch is CancellationError { throw HubClientError.transport(.cancelled) }
    }

    private static func validHeaderName(_ value: String) -> Bool {
        !value.isEmpty && value.unicodeScalars.allSatisfy { scalar in
            scalar.value > 32 && scalar.value < 127 && !"()<>@,;:\\\"/[]?={} \t".unicodeScalars.contains(scalar)
        }
    }

    private static func validHeaderValue(_ value: String) -> Bool {
        !value.contains("\r") && !value.contains("\n")
    }
}

private enum PairingResponseParser {
    static func parse(_ data: Data) throws -> (device: HubDevice, token: HubDeviceToken) {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let deviceObject = object["device"],
              let rawToken = object["deviceToken"] as? String
        else { throw HubClientError.invalidResponse }
        do {
            let deviceData = try JSONSerialization.data(withJSONObject: deviceObject)
            return (
                try HubJSON.decoder().decode(HubDevice.self, from: deviceData),
                try HubDeviceToken(rawToken)
            )
        } catch let error as HubSecretError {
            throw HubClientError.secret(error)
        } catch {
            throw HubClientError.invalidResponse
        }
    }
}

private enum CreatedShareParser {
    static func parse(_ data: Data) throws -> HubCreatedShare {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let idValue = object["shareID"] as? String,
              let shareID = UUID(uuidString: idValue),
              let tokenValue = object["shareToken"] as? String
        else { throw HubClientError.invalidResponse }
        do {
            let expiresAt = (object["expiresAt"] as? String).flatMap(HubJSON.parseDate)
            return HubCreatedShare(shareID: shareID, token: try HubShareToken(tokenValue), expiresAt: expiresAt)
        } catch let error as HubSecretError {
            throw HubClientError.secret(error)
        }
    }
}

private func validateTranscript(_ segments: [HubTranscriptSegment]) throws {
    var previousStart: Int64 = -1
    for segment in segments {
        guard segment.startMs >= previousStart,
              segment.endMs > segment.startMs,
              !segment.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              segment.text.count <= 20_000,
              segment.confidence.map({ (0 ... 1).contains($0) }) ?? true
        else { throw HubClientError.invalidModel("transcript_invalid") }
        previousStart = segment.startMs
    }
}

private func validateChapters(_ chapters: [HubChapterMarker]) throws {
    var previousEnd: Int64 = 0
    for chapter in chapters {
        guard chapter.startMs >= previousEnd,
              chapter.endMs > chapter.startMs,
              !chapter.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              chapter.title.count <= 300,
              chapter.summary.count <= 10_000
        else { throw HubClientError.invalidModel("chapters_invalid") }
        previousEnd = chapter.endMs
    }
}
