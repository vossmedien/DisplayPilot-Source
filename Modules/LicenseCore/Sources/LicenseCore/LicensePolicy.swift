import Foundation

public struct LicensePolicy: Equatable, Sendable {
    public static let current = LicensePolicy(
        productID: "displaypilot",
        trialDays: 14,
        maximumActiveMacs: 3,
        maximumActiveHubs: 1,
        includedUpdateCalendarMonths: 24,
        maximumFutureSkew: 5 * 60,
        maximumUpdateSessionLifetime: 15 * 60
    )

    public let productID: String
    public let trialDays: Int
    public let maximumActiveMacs: Int
    public let maximumActiveHubs: Int
    public let includedUpdateCalendarMonths: Int
    public let maximumFutureSkew: TimeInterval
    public let maximumUpdateSessionLifetime: TimeInterval

    public init(
        productID: String,
        trialDays: Int,
        maximumActiveMacs: Int,
        maximumActiveHubs: Int,
        includedUpdateCalendarMonths: Int,
        maximumFutureSkew: TimeInterval,
        maximumUpdateSessionLifetime: TimeInterval
    ) {
        self.productID = productID
        self.trialDays = trialDays
        self.maximumActiveMacs = maximumActiveMacs
        self.maximumActiveHubs = maximumActiveHubs
        self.includedUpdateCalendarMonths = includedUpdateCalendarMonths
        self.maximumFutureSkew = maximumFutureSkew
        self.maximumUpdateSessionLifetime = maximumUpdateSessionLifetime
    }

    public func updateEligibilityEnd(for purchaseDate: Date) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar.date(byAdding: .month, value: includedUpdateCalendarMonths, to: purchaseDate)
    }
}
