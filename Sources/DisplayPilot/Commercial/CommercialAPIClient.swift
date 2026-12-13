import Foundation

enum CommercialAPIError: LocalizedError {
    case unavailable
    case invalidEndpoint
    case untrustedResponse
    case invalidResponse
    case rejected(statusCode: Int, code: String)
    case deviceLimit(entitlement: SignedCommercialEntitlement, devices: [CommercialDevice])
    case definitiveDeny(entitlement: SignedCommercialEntitlement, code: String)

    var errorDescription: String? {
        switch self {
        case .unavailable:
            "Der Commercial-Service ist in diesem Build nicht konfiguriert."
        case .invalidEndpoint:
            "Der Commercial-Endpunkt erfüllt die Sicherheitsrichtlinie nicht."
        case .untrustedResponse:
            "Die Commercial-Antwort stammt nicht vom konfigurierten Ursprung."
        case .invalidResponse:
            "Der Commercial-Service hat eine ungültige Antwort geliefert."
        case .rejected(_, let code):
            CommercialServerErrorMessage.description(for: code)
        case .deviceLimit:
            "Das Geräte-Limit ist erreicht. Deaktiviere zuerst einen anderen Mac."
        case .definitiveDeny(_, let code):
            CommercialServerErrorMessage.description(for: code)
        }
    }
}

protocol CommercialAPIProviding: Sendable {
    func startTrial(email: String, installationID: String, deviceLabel: String) async throws -> SignedCommercialEntitlement
    func activate(licenseKey: String, installationID: String, deviceLabel: String) async throws -> LicenseActivationResponse
    func restore(email: String) async throws -> LicenseRestoreResponse
    func listDevices(licenseKey: String) async throws -> DeviceListResponse
    func deactivateDevice(licenseKey: String, deviceID: UUID) async throws -> [CommercialDevice]
    func refresh(token: String, installationID: String) async throws -> SignedCommercialEntitlement
}

struct CommercialAPIClient: CommercialAPIProviding, Sendable {
    let baseURL: URL?
    let session: URLSession
    private let endpointPolicy: CommercialEndpointPolicy?
    private let redirectDelegate: CommercialRedirectDelegate?

    init(baseURL: URL?, session: URLSession? = nil) {
        self.baseURL = baseURL
        let policy = baseURL.flatMap { try? CommercialEndpointPolicy(baseURL: $0) }
        self.endpointPolicy = policy
        let delegate = policy.map(CommercialRedirectDelegate.init(policy:))
        self.redirectDelegate = delegate
        self.session = session ?? URLSession(
            configuration: .ephemeral,
            delegate: delegate,
            delegateQueue: nil
        )
    }

    func startTrial(email: String, installationID: String, deviceLabel: String) async throws -> SignedCommercialEntitlement {
        struct Request: Encodable { let email: String; let installationID: String; let deviceLabel: String }
        return try await send(
            path: "v1/trials/start",
            body: Request(email: email, installationID: installationID, deviceLabel: deviceLabel),
            as: TrialStartResponse.self
        ).entitlement
    }

    func activate(licenseKey: String, installationID: String, deviceLabel: String) async throws -> LicenseActivationResponse {
        struct Request: Encodable { let licenseKey: String; let installationID: String; let deviceLabel: String }
        return try await send(
            path: "v1/licenses/activate",
            body: Request(licenseKey: licenseKey, installationID: installationID, deviceLabel: deviceLabel),
            as: LicenseActivationResponse.self
        )
    }

    func restore(email: String) async throws -> LicenseRestoreResponse {
        struct Request: Encodable { let email: String }
        return try await send(path: "v1/licenses/restore", body: Request(email: email), as: LicenseRestoreResponse.self)
    }

    func listDevices(licenseKey: String) async throws -> DeviceListResponse {
        struct Request: Encodable { let licenseKey: String }
        return try await send(path: "v1/licenses/devices/list", body: Request(licenseKey: licenseKey), as: DeviceListResponse.self)
    }

    func deactivateDevice(licenseKey: String, deviceID: UUID) async throws -> [CommercialDevice] {
        struct Request: Encodable { let licenseKey: String; let deviceID: UUID }
        struct Response: Decodable { let devices: [CommercialDevice] }
        return try await send(
            path: "v1/licenses/devices/deactivate",
            body: Request(licenseKey: licenseKey, deviceID: deviceID),
            as: Response.self
        ).devices
    }

    func refresh(token: String, installationID: String) async throws -> SignedCommercialEntitlement {
        struct Request: Encodable { let token: String; let installationID: String }
        return try await send(
            path: "v1/entitlements/refresh",
            body: Request(token: token, installationID: installationID),
            as: EntitlementRefreshResponse.self
        ).entitlement
    }

    private func send<Body: Encodable, Response: Decodable>(
        path: String,
        method: String = "POST",
        body: Body?,
        as responseType: Response.Type
    ) async throws -> Response {
        guard baseURL != nil else { throw CommercialAPIError.unavailable }
        guard let endpointPolicy else { throw CommercialAPIError.invalidEndpoint }
        let url = try endpointPolicy.endpoint(path: path)
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw CommercialAPIError.invalidResponse }
        guard let responseURL = http.url,
              (try? endpointPolicy.validateResponseURL(responseURL)) != nil
        else { throw CommercialAPIError.untrustedResponse }
        if (200..<300).contains(http.statusCode) {
            return try JSONDecoder().decode(responseType, from: data)
        }
        if http.statusCode == 409,
           let limit = try? JSONDecoder().decode(DeviceLimitResponse.self, from: data) {
            throw CommercialAPIError.deviceLimit(entitlement: limit.entitlement, devices: limit.devices)
        }
        let error = try? JSONDecoder().decode(ErrorResponse.self, from: data)
        if let entitlement = error?.entitlement,
           entitlement.claims.state.isDefinitiveSignedDeny {
            throw CommercialAPIError.definitiveDeny(
                entitlement: entitlement,
                code: error?.error ?? "definitive_deny"
            )
        }
        throw CommercialAPIError.rejected(statusCode: http.statusCode, code: error?.error ?? "http_\(http.statusCode)")
    }
}

private struct DeviceLimitResponse: Decodable {
    let entitlement: SignedCommercialEntitlement
    let devices: [CommercialDevice]
}

private struct ErrorResponse: Decodable {
    let error: String
    let entitlement: SignedCommercialEntitlement?
}
