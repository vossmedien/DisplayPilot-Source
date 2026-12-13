import Foundation

struct WebOSInputSwitchingService: WebOSInputSwitching, WebOSTrustManaging {
    let trustStore: any WebOSTrustStoring

    init(trustStore: any WebOSTrustStoring = SecureWebOSTrustStore()) {
        self.trustStore = trustStore
    }

    func trustState(for host: String) -> WebOSTrustBindingState {
        (try? trustStore.state(for: host)) ?? .unavailable
    }

    func resetTrust(for host: String) throws {
        try trustStore.reset(host: host)
    }
}
