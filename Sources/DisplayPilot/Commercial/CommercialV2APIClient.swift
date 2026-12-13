import Foundation
enum CommercialV2APIError: LocalizedError, Sendable {
    case unavailable
    case invalidEndpoint
    case untrustedResponse
    case invalidResponse
    case rejected(statusCode: Int, code: String)
    case deviceLimit(devices: [CommercialDevice])
    case signedDeny(receipt: CommercialV2SignedProductReceipt, code: String)
    case releaseWithheld
    case updateOutsideEligibility(updateEligibleUntil: String?, releasePublishedAt: String?)

    var errorDescription: String? {
        switch self {
        case .unavailable: "Der Commercial-Service ist in diesem Build nicht konfiguriert."
        case .invalidEndpoint: "Der Commercial-Endpunkt erfüllt die Sicherheitsrichtlinie nicht."
        case .untrustedResponse: "Die Commercial-Antwort stammt nicht vom konfigurierten Ursprung."
        case .invalidResponse: "Der Commercial-Service hat eine ungültige V2-Antwort geliefert."
        case .rejected(_, let code): CommercialServerErrorMessage.description(for: code)
        case .deviceLimit: "Drei Macs sind bereits aktiv. Deaktiviere zuerst ein anderes Gerät."
        case .signedDeny(_, let code): CommercialServerErrorMessage.description(for: code)
        case .releaseWithheld: "Der Release ist noch nicht zur Aktualisierung veröffentlicht."
        case .updateOutsideEligibility: "Dieser Release wurde nach dem enthaltenen Updatezeitraum veröffentlicht und benötigt eine neue vollständige Lizenz."
        }
    }
}

protocol CommercialV2APIProviding: Sendable {
    func claimManagedFullAccess(installationID: String, deviceLabel: String) async throws -> CommercialV2SignedProductReceipt
    func startTrial(email: String, installationID: String, deviceLabel: String) async throws -> CommercialV2SignedProductReceipt
    func createHubTrialCode(receiptToken: String, bindingID: String) async throws -> CommercialV2HubTrialCode
    func activate(licenseKey: String, installationID: String, deviceLabel: String) async throws -> CommercialV2ActivationResponse
    func restore(email: String) async throws -> LicenseRestoreResponse
    func listDevices(licenseKey: String) async throws -> CommercialV2DeviceListResponse
    func deactivateDevice(licenseKey: String, deviceID: UUID) async throws -> [CommercialDevice]
    func renameDevice(licenseKey: String, deviceID: UUID, label: String) async throws -> [CommercialDevice]
    func refresh(receiptToken: String, bindingID: String) async throws -> CommercialV2RefreshResponse
    func releaseCatalog() async throws -> CommercialV2ReleaseCatalog
    func updateSession(receiptToken: String, bindingID: String) async throws -> CommercialV2UpdateSessionResponse
}

extension CommercialV2APIProviding {
    func createHubTrialCode(receiptToken: String, bindingID: String) async throws -> CommercialV2HubTrialCode {
        throw CommercialV2APIError.unavailable
    }
}

struct CommercialV2APIClient: CommercialV2APIProviding, Sendable {
    let baseURL: URL?
    let session: URLSession
    private let endpointPolicy: CommercialEndpointPolicy?
    private let redirectDelegate: CommercialRedirectDelegate?

    init(baseURL: URL?, session: URLSession? = nil) {
        self.baseURL = baseURL
        let policy = baseURL.flatMap { try? CommercialEndpointPolicy(baseURL: $0) }
        endpointPolicy = policy
        let delegate = policy.map(CommercialRedirectDelegate.init(policy:))
        redirectDelegate = delegate
        self.session = session ?? URLSession(
            configuration: .ephemeral,
            delegate: delegate,
            delegateQueue: nil
        )
    }

    func startTrial(
        email: String,
        installationID: String,
        deviceLabel: String
    ) async throws -> CommercialV2SignedProductReceipt {
        struct Body: Encodable { let email: String; let installationID: String; let deviceLabel: String }
        return try await send(
            path: "v2/trials/start",
            body: Body(email: email, installationID: installationID, deviceLabel: deviceLabel),
            as: CommercialV2TrialResponse.self
        ).receipt
    }

    func createHubTrialCode(receiptToken: String, bindingID: String) async throws -> CommercialV2HubTrialCode {
        struct Body: Encodable { let receiptToken: String; let bindingID: String }
        return try await send(
            path: "v2/trials/hub-code",
            body: Body(receiptToken: receiptToken, bindingID: bindingID),
            as: CommercialV2HubTrialCode.self
        )
    }

    func activate(
        licenseKey: String,
        installationID: String,
        deviceLabel: String
    ) async throws -> CommercialV2ActivationResponse {
        struct Body: Encodable { let licenseKey: String; let installationID: String; let deviceLabel: String }
        return try await send(
            path: "v2/licenses/activate",
            body: Body(licenseKey: licenseKey, installationID: installationID, deviceLabel: deviceLabel),
            as: CommercialV2ActivationResponse.self
        )
    }

    func restore(email: String) async throws -> LicenseRestoreResponse {
        struct Body: Encodable { let email: String }
        return try await send(path: "v2/licenses/restore", body: Body(email: email), as: LicenseRestoreResponse.self)
    }

    func listDevices(licenseKey: String) async throws -> CommercialV2DeviceListResponse {
        struct Body: Encodable { let licenseKey: String }
        return try await send(
            path: "v2/licenses/devices/list",
            body: Body(licenseKey: licenseKey),
            as: CommercialV2DeviceListResponse.self
        )
    }

    func deactivateDevice(licenseKey: String, deviceID: UUID) async throws -> [CommercialDevice] {
        struct Body: Encodable { let licenseKey: String; let deviceID: UUID }
        struct Response: Decodable { let devices: [CommercialDevice] }
        return try await send(
            path: "v2/licenses/devices/deactivate",
            body: Body(licenseKey: licenseKey, deviceID: deviceID),
            as: Response.self
        ).devices
    }

    func renameDevice(
        licenseKey: String,
        deviceID: UUID,
        label: String
    ) async throws -> [CommercialDevice] {
        struct Body: Encodable { let licenseKey: String; let deviceID: UUID; let label: String }
        struct Response: Decodable { let devices: [CommercialDevice] }
        return try await send(
            path: "v2/licenses/devices/rename",
            body: Body(licenseKey: licenseKey, deviceID: deviceID, label: label),
            as: Response.self
        ).devices
    }

    func refresh(receiptToken: String, bindingID: String) async throws -> CommercialV2RefreshResponse {
        struct Body: Encodable { let receiptToken: String; let bindingID: String }
        return try await send(
            path: "v2/receipts/refresh",
            body: Body(receiptToken: receiptToken, bindingID: bindingID),
            as: CommercialV2RefreshResponse.self
        )
    }

    func releaseCatalog() async throws -> CommercialV2ReleaseCatalog {
        try await sendWithoutBody(path: "v2/releases/latest", as: CommercialV2ReleaseCatalog.self)
    }

    func updateSession(
        receiptToken: String,
        bindingID: String
    ) async throws -> CommercialV2UpdateSessionResponse {
        struct Body: Encodable { let receiptToken: String; let bindingID: String }
        return try await send(
            path: "v2/updates/session",
            body: Body(receiptToken: receiptToken, bindingID: bindingID),
            as: CommercialV2UpdateSessionResponse.self
        )
    }

    private func sendWithoutBody<Response: Decodable>(
        path: String,
        as responseType: Response.Type
    ) async throws -> Response {
        try await request(path: path, method: "GET", body: nil, as: responseType)
    }

    func send<Body: Encodable, Response: Decodable>(
        path: String,
        body: Body,
        as responseType: Response.Type
    ) async throws -> Response {
        try await request(path: path, method: "POST", body: try JSONEncoder().encode(body), as: responseType)
    }

    private func request<Response: Decodable>(
        path: String,
        method: String,
        body: Data?,
        as responseType: Response.Type
    ) async throws -> Response {
        guard baseURL != nil else { throw CommercialV2APIError.unavailable }
        guard let endpointPolicy else { throw CommercialV2APIError.invalidEndpoint }
        var request = URLRequest(url: try endpointPolicy.endpoint(path: path))
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        let (data, response) = try await session.data(for: request)
        guard data.count <= 2 * 1_024 * 1_024,
              let http = response as? HTTPURLResponse
        else { throw CommercialV2APIError.invalidResponse }
        guard let responseURL = http.url,
              (try? endpointPolicy.validateResponseURL(responseURL)) != nil
        else { throw CommercialV2APIError.untrustedResponse }
        if (200..<300).contains(http.statusCode) {
            do { return try JSONDecoder().decode(responseType, from: data) }
            catch { throw CommercialV2APIError.invalidResponse }
        }
        let error = try? JSONDecoder().decode(ErrorResponse.self, from: data)
        if http.statusCode == 409, error?.error == "device_limit_reached" {
            let limit = try? JSONDecoder().decode(DeviceLimitResponse.self, from: data)
            throw CommercialV2APIError.deviceLimit(devices: limit?.devices ?? [])
        }
        if let receipt = error?.receipt {
            throw CommercialV2APIError.signedDeny(
                receipt: receipt,
                code: error?.error ?? "signed_deny"
            )
        }
        if http.statusCode == 409, error?.error == "release_withheld" {
            throw CommercialV2APIError.releaseWithheld
        }
        if http.statusCode == 403, error?.error == "release_outside_update_window" {
            throw CommercialV2APIError.updateOutsideEligibility(
                updateEligibleUntil: error?.updateEligibleUntil,
                releasePublishedAt: error?.releasePublishedAt
            )
        }
        throw CommercialV2APIError.rejected(
            statusCode: http.statusCode,
            code: error?.error ?? "http_\(http.statusCode)"
        )
    }
}

private struct DeviceLimitResponse: Decodable {
    let devices: [CommercialDevice]
}

private struct ErrorResponse: Decodable {
    let error: String
    let receipt: CommercialV2SignedProductReceipt?
    let updateEligibleUntil: String?
    let releasePublishedAt: String?
}
