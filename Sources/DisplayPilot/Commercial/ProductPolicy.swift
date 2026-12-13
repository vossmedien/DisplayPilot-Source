import Foundation

struct ProductPolicy: Equatable, Sendable {
    static let current = ProductPolicy(
        productID: "displaypilot",
        versionSeries: "published-at-eligible",
        entitlementSchemaVersion: 2,
        trialDays: 14,
        deviceLimit: 3,
        hubLimit: 1,
        currencyCode: "EUR",
        priceCents: 2_990,
        refundDays: 30,
        includedUpdateCalendarMonths: 24,
        // Tier metadata is shipped and tested now, but the current distribution
        // remains full-access. A later deliberate product-policy release can
        // enable Free/Pro gates without changing feature IDs or user settings.
        featureTierGatesEnabled: false,
        maximumFutureSkew: 5 * 60,
        // Legacy V1 clients and explicitly managed V2 access use these bounded
        // intervals; ordinary paid V2 receipts remain offline-first.
        periodicRefreshInterval: 6 * 60 * 60,
        minimumEventRefreshInterval: 5 * 60
    )

    let productID: String
    let versionSeries: String
    let entitlementSchemaVersion: Int
    let trialDays: Int
    let deviceLimit: Int
    let hubLimit: Int
    let currencyCode: String
    let priceCents: Int
    let refundDays: Int
    let includedUpdateCalendarMonths: Int
    let featureTierGatesEnabled: Bool
    let maximumFutureSkew: TimeInterval
    let periodicRefreshInterval: TimeInterval
    let minimumEventRefreshInterval: TimeInterval
}
