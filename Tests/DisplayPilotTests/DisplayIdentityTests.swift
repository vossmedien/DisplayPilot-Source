import CoreGraphics
import XCTest
@testable import DisplayPilot

final class DisplayIdentityTests: XCTestCase {
    func testKnownHardwareSignaturesResolveCurrentExternalDisplays() {
        XCTAssertEqual(DisplayIdentity.identity(forVendorID: 0x1E6D, productID: 0x83CD), .lg)
        XCTAssertEqual(DisplayIdentity.identity(forVendorID: 0x4D67, productID: 0x3418), .ultrawide)
    }

    func testDisplayIdentityFallsBackToHardwareSignature() {
        let display = DimmableDisplay(
            id: 4,
            persistentID: "00000000-0000-4000-8000-000000000004",
            name: "Display 4",
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            isBuiltIn: false,
            vendorID: 0x1E6D,
            productID: 0x83CD
        )

        XCTAssertEqual(DisplayIdentity.knownIdentity(for: display), .lg)
    }
}
