import Foundation
import XCTest
@testable import RecorderHub

final class EndpointPolicyTests: XCTestCase {
    func testHTTPSAndExplicitLoopbackHTTPAreAcceptedAndNormalized() throws {
        let https = try HubEndpoint(try XCTUnwrap(URL(string: "https://hub.example:8443/")))
        let localhost = try HubEndpoint(try XCTUnwrap(URL(string: "http://localhost:8780")))
        let ipv4 = try HubEndpoint(try XCTUnwrap(URL(string: "http://127.10.20.30:8780/")))
        let ipv6 = try HubEndpoint(try XCTUnwrap(URL(string: "http://[::1]:8780")))

        XCTAssertEqual(https.baseURL.absoluteString, "https://hub.example:8443/")
        XCTAssertEqual(localhost.baseURL.absoluteString, "http://localhost:8780/")
        XCTAssertTrue(HubEndpoint.isLoopback(ipv4.baseURL.host ?? ""))
        XCTAssertTrue(HubEndpoint.isLoopback(ipv6.baseURL.host ?? ""))
        XCTAssertEqual(https.identifier.count, 64)
    }

    func testRemoteHTTPCredentialsPathsQueriesAndLookalikesFailClosed() throws {
        let rejected: [(String, HubEndpointError)] = [
            ("http://hub.example", .insecureRemoteEndpoint),
            ("http://localhost.evil.example", .insecureRemoteEndpoint),
            ("https://user:password@hub.example", .credentialsNotAllowed),
            ("https://hub.example/subpath", .pathNotAllowed),
            ("https://hub.example/?token=secret", .queryOrFragmentNotAllowed),
            ("https://hub.example/#fragment", .queryOrFragmentNotAllowed)
        ]
        for (value, expected) in rejected {
            XCTAssertThrowsError(try HubEndpoint(try XCTUnwrap(URL(string: value)))) { error in
                XCTAssertEqual(error as? HubEndpointError, expected, value)
            }
        }
    }

    func testUploadLocationsMustStayOnTheExactOriginAndTUSPath() throws {
        let endpoint = try HubEndpoint(try XCTUnwrap(URL(string: "https://hub.example")))
        let uploadID = UUID()
        let uploadPath = "/api/v1/uploads/\(uploadID.uuidString.lowercased())"
        let upload = try endpoint.resolveUploadLocation(uploadPath)
        XCTAssertEqual(upload.absoluteString, "https://hub.example\(uploadPath)")

        for location in [
            "https://evil.example\(uploadPath)",
            "//evil.example\(uploadPath)",
            "/api/v1/videos/\(uploadID.uuidString)",
            "\(uploadPath)?token=secret",
            "/api/v1/uploads/not-a-uuid",
            "\(uploadPath)/extra"
        ] {
            XCTAssertThrowsError(try endpoint.resolveUploadLocation(location), location)
        }
    }
}
