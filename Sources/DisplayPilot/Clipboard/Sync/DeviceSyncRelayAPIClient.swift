import CryptoKit
import Foundation

actor DeviceSyncRelayAPIClient {
    typealias CommercialAccessRevocationHandler = @MainActor @Sendable () async -> Void

    enum Authorization: Sendable {
        case none
        case bootstrap(entitlement: String)
        case localDevelopment
        case device(state: DeviceSyncLocalState, signingPrivateKey: Data)
    }

    func checkHealth() async throws {
        struct HealthResponse: Decodable, Sendable { let status: String }
        let url = try policy.endpoint(path: "health/ready")
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  let responseURL = http.url,
                  policy.validatesResponse(responseURL)
            else { throw DeviceSyncError.incompatibleResponse }
            guard (200..<300).contains(http.statusCode) else {
                let responseError = await classify(status: http.statusCode, data: data)
                throw responseError
            }
            let health: HealthResponse
            do {
                health = try decoder.decode(HealthResponse.self, from: data)
            } catch {
                throw DeviceSyncError.incompatibleResponse
            }
            guard health.status == "ready" else { throw DeviceSyncError.serverMaintenance }
        } catch let error as DeviceSyncError {
            throw error
        } catch {
            throw DeviceSyncError.relayUnavailable
        }
    }

    func checkBootstrapAuthorization(_ authorization: Authorization) async throws {
        let response: DeviceSyncEmptyResponse = try await send(
            path: "v1/sync/bootstrap/check",
            body: DeviceSyncEmptyResponse(ok: true),
            authorization: authorization
        )
        guard response.ok else { throw DeviceSyncError.incompatibleResponse }
    }

    private let policy: DeviceSyncRelayEndpointPolicy
    private let session: URLSession
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let commercialAccessRevocationHandler: CommercialAccessRevocationHandler

    init(
        baseURL: URL,
        allowsLocalHTTP: Bool = false,
        session: URLSession? = nil,
        commercialAccessRevocationHandler: @escaping CommercialAccessRevocationHandler = {}
    ) throws {
        let policy = try DeviceSyncRelayEndpointPolicy(baseURL: baseURL, allowsLocalHTTP: allowsLocalHTTP)
        self.policy = policy
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 15
            configuration.timeoutIntervalForResource = 35
            configuration.waitsForConnectivity = false
            self.session = URLSession(
                configuration: configuration,
                delegate: DeviceSyncRelayRedirectDelegate(policy: policy),
                delegateQueue: nil
            )
        }
        encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.commercialAccessRevocationHandler = commercialAccessRevocationHandler
    }

    func send<Body: Encodable & Sendable, Response: Decodable & Sendable>(
        path: String,
        body: Body,
        authorization: Authorization
    ) async throws -> Response {
        let data = try encoder.encode(body)
        let url = try policy.endpoint(path: path)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.httpBody = data
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        try authorize(&request, path: "/\(path)", body: data, authorization: authorization)
        do {
            let (responseData, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  let responseURL = http.url,
                  policy.validatesResponse(responseURL)
            else { throw DeviceSyncError.invalidServerResponse }
            guard (200..<300).contains(http.statusCode) else {
                let responseError = await classify(status: http.statusCode, data: responseData)
                throw responseError
            }
            do {
                return try decoder.decode(Response.self, from: responseData)
            } catch {
                throw DeviceSyncError.incompatibleResponse
            }
        } catch let error as DeviceSyncError {
            throw error
        } catch {
            throw DeviceSyncError.relayUnavailable
        }
    }

    private func authorize(
        _ request: inout URLRequest,
        path: String,
        body: Data,
        authorization: Authorization
    ) throws {
        switch authorization {
        case .none:
            break
        case .bootstrap(let entitlement):
            guard !entitlement.isEmpty else { throw DeviceSyncError.trialOrLicenseRequired }
            request.setValue("Bearer \(entitlement)", forHTTPHeaderField: "Authorization")
        case .localDevelopment:
            request.setValue("1", forHTTPHeaderField: "X-DisplayPilot-Development-Access")
        case .device(let state, let privateKeyData):
            let timestamp = String(Int64(Date().timeIntervalSince1970))
            let nonce = UUID().uuidString.lowercased()
            let bodyHash = Self.hex(Data(SHA256.hash(data: body)))
            let canonical = Data("POST\n\(path)\n\(timestamp)\n\(nonce)\n\(bodyHash)".utf8)
            let key = try P256.Signing.PrivateKey(rawRepresentation: privateKeyData)
            let signature = try key.signature(for: canonical).derRepresentation.base64URLEncodedString()
            request.setValue(
                "Device \(state.deviceIdentifier).\(state.deviceCredential)",
                forHTTPHeaderField: "Authorization"
            )
            request.setValue(timestamp, forHTTPHeaderField: "X-DisplayPilot-Timestamp")
            request.setValue(nonce, forHTTPHeaderField: "X-DisplayPilot-Nonce")
            request.setValue(signature, forHTTPHeaderField: "X-DisplayPilot-Signature")
        }
    }

    private func classify(status: Int, data: Data) async -> DeviceSyncError {
        struct ErrorBody: Decodable { let error: String }
        let code = (try? decoder.decode(ErrorBody.self, from: data).error) ?? ""
        if [
            "license_revoked", "product_access_revoked", "receipt_denied",
            "entitlement_no_longer_active"
        ].contains(code) {
            await commercialAccessRevocationHandler()
            return .licenseExpiredOrRevoked
        }
        if status == 401 || status == 403 {
            if code == "pairing_secret_invalid" || code == "pairing_receipt_invalid" {
                return .invalidPairingCode
            }
            if code == "recovery_invalid" { return .invalidRecoveryCode }
            if code == "device_revoked" { return .deviceRevoked }
            if code == "entitlement_required" { return .trialOrLicenseRequired }
            if ["entitlement_invalid", "entitlement_denied"].contains(code) {
                return .licenseExpiredOrRevoked
            }
            if code == "pairing_entitlement_mismatch" || code == "recovery_entitlement_mismatch" {
                return .deviceRevoked
            }
            return .incompatibleResponse
        }
        if status == 404 {
            if code == "pairing_not_found" { return .invalidPairingCode }
            // A relay URL is configured at this point. An unknown route is a
            // client/server contract mismatch, not missing local configuration.
            return .incompatibleResponse
        }
        if status == 409 {
            if code == "pairing_used" { return .pairingAlreadyUsed }
            if code == "pairing_pending" { return .pairingNotApproved }
            if code == "key_epoch_conflict" || code == "key_epoch_stale" { return .keyEpochUnavailable }
        }
        if status == 410 { return .pairingExpired }
        if status == 503 { return .serverMaintenance }
        return status >= 500 ? .relayUnavailable : .incompatibleResponse
    }

    static func sha256(_ value: String) -> String {
        hex(Data(SHA256.hash(data: Data(value.utf8))))
    }

    private static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}
