import XCTest
@testable import DisplayPilot

@MainActor
final class UpdateServiceTests: XCTestCase {
    func testSparkleNeedsTheLinkedFrameworkASecureFeedAndAKey() {
        let feed = "https://updates.displaypilot.example/appcast.xml"
        XCTAssertTrue(UpdateAvailabilityPolicy.usesSparkle(linksSparkle: true, feedURL: feed, publicKey: "key"))
        XCTAssertFalse(UpdateAvailabilityPolicy.usesSparkle(linksSparkle: false, feedURL: feed, publicKey: "key"))
        XCTAssertFalse(UpdateAvailabilityPolicy.usesSparkle(linksSparkle: true, feedURL: nil, publicKey: "key"))
        XCTAssertFalse(UpdateAvailabilityPolicy.usesSparkle(
            linksSparkle: true,
            feedURL: "http://updates.displaypilot.example/appcast.xml",
            publicKey: "key"
        ))
        XCTAssertFalse(UpdateAvailabilityPolicy.usesSparkle(linksSparkle: true, feedURL: feed, publicKey: nil))
        XCTAssertFalse(UpdateAvailabilityPolicy.usesSparkle(linksSparkle: true, feedURL: feed, publicKey: "  "))
    }

    func testWithoutProviderTheCheckOpensTheReleasePage() {
        var opened: [URL] = []
        let service = UpdateService(provider: nil, openURL: { opened.append($0) })

        service.checkForUpdates()

        XCTAssertEqual(
            opened.map(\.absoluteString),
            ["https://github.com/vossmedien/DisplayPilot-Source/releases"]
        )
    }

    func testLockedSessionCancelsAndBlocksUpdateChecksUntilResume() {
        var opened: [URL] = []
        let provider = UpdateProviderSpy()
        let service = UpdateService(provider: provider, openURL: { opened.append($0) })
        let fallback = UpdateService(provider: nil, openURL: { opened.append($0) })

        service.beginSessionSecuritySuspension()
        fallback.beginSessionSecuritySuspension()
        service.checkForUpdates()
        fallback.checkForUpdates()

        XCTAssertEqual(provider.cancellations, 1)
        XCTAssertEqual(provider.checks, 0)
        XCTAssertTrue(opened.isEmpty)

        service.resumeAfterSessionSecurity()
        service.checkForUpdates()

        XCTAssertEqual(provider.checks, 1)
        XCTAssertTrue(opened.isEmpty)
    }
}

@MainActor
private final class UpdateProviderSpy: UpdateProviding {
    private(set) var checks = 0
    private(set) var cancellations = 0

    func checkForUpdates() { checks += 1 }
    func cancelForSessionSecurity() { cancellations += 1 }
}
