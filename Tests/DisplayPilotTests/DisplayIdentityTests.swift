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
            persistentID: "C34D8D77-1768-482A-AA6C-5263A0B7B37A",
            name: "Display 4",
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            isBuiltIn: false,
            vendorID: 0x1E6D,
            productID: 0x83CD
        )

        XCTAssertEqual(DisplayIdentity.knownIdentity(for: display), .lg)
    }
}
