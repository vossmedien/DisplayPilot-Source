import XCTest
@testable import DisplayPilot

final class HTTPSEndpointPolicyTests: XCTestCase {
    func testCanonicalHTTPSOriginAndSameOriginRedirectAreAccepted() throws {
        let policy = try HTTPSEndpointPolicy(
            baseURL: XCTUnwrap(URL(string: "https://api.displaypilot.example"))
        )
        let endpoint = try policy.endpoint(path: "v1/sync/groups/create")
        XCTAssertEqual(endpoint.absoluteString, "https://api.displaypilot.example/v1/sync/groups/create")
        XCTAssertNoThrow(try policy.validateRedirect(
            from: endpoint,
            to: XCTUnwrap(URL(string: "https://api.displaypilot.example/v1/sync/groups/current?retry=1"))
        ))
    }

    func testBaseEndpointRejectsDowngradePortUserInfoFragmentAndPath() throws {
        let cases: [(String, HTTPSEndpointPolicyError)] = [
            ("http://api.displaypilot.example", .httpsRequired),
            ("https://api.displaypilot.example:443", .explicitPortForbidden),
            ("https://user:secret@api.displaypilot.example", .userInfoForbidden),
            ("https://api.displaypilot.example#fragment", .fragmentForbidden),
            ("https://api.displaypilot.example?mode=test", .queryForbidden),
            ("https://api.displaypilot.example/v1", .basePathForbidden)
        ]
        for (value, expected) in cases {
            XCTAssertThrowsError(try HTTPSEndpointPolicy(baseURL: XCTUnwrap(URL(string: value))), value) {
                XCTAssertEqual($0 as? HTTPSEndpointPolicyError, expected)
            }
        }
    }

    func testBaseEndpointRejectsIPTrailingDotAndInvalidHosts() throws {
        let values = [
            "https://127.0.0.1",
            "https://[2001:db8::1]",
            "https://api.displaypilot.example.",
            "https://localhost",
            "https://bad_host.example",
            "https://-api.displaypilot.example"
        ]
        for value in values {
            XCTAssertThrowsError(try HTTPSEndpointPolicy(baseURL: XCTUnwrap(URL(string: value))), value) {
                XCTAssertEqual($0 as? HTTPSEndpointPolicyError, .invalidHost)
            }
        }
    }

    func testEndpointRejectsTraversalAndMalformedRelativePaths() throws {
        let policy = try HTTPSEndpointPolicy(
            baseURL: XCTUnwrap(URL(string: "https://api.displaypilot.example"))
        )
        for path in ["", "/v1/refresh", "v1/../admin", "v1/%2e%2e/admin", "v1\\refresh"] {
            XCTAssertThrowsError(try policy.endpoint(path: path), path) {
                XCTAssertEqual($0 as? HTTPSEndpointPolicyError, .invalidPath)
            }
        }
    }

    func testRedirectRejectsCrossOriginDowngradeAndAllEndpointAmbiguities() throws {
        let policy = try HTTPSEndpointPolicy(
            baseURL: XCTUnwrap(URL(string: "https://api.displaypilot.example"))
        )
        let source = try policy.endpoint(path: "v1/sync/groups/create")
        let destinations = [
            "https://other.displaypilot.example/v1/refresh",
            "http://api.displaypilot.example/v1/refresh",
            "https://api.displaypilot.example:443/v1/refresh",
            "https://user@api.displaypilot.example/v1/refresh",
            "https://127.0.0.1/v1/refresh",
            "https://api.displaypilot.example./v1/refresh",
            "https://api.displaypilot.example/v1/refresh#token"
        ]
        for value in destinations {
            XCTAssertThrowsError(try policy.validateRedirect(
                from: source,
                to: XCTUnwrap(URL(string: value))
            ), value)
        }
    }

    func testExternalURLsUseSameHTTPSOriginRules() throws {
        XCTAssertNoThrow(try HTTPSEndpointPolicy.validateExternalHTTPSURL(
            XCTUnwrap(URL(string: "https://displaypilot.example/page?campaign=launch"))
        ))
        for value in [
            "http://displaypilot.example/buy",
            "https://displaypilot.example:8443/buy",
            "https://displaypilot.example./buy",
            "https://127.0.0.1/buy",
            "https://user@displaypilot.example/buy",
            "https://displaypilot.example/buy#checkout"
        ] {
            XCTAssertThrowsError(try HTTPSEndpointPolicy.validateExternalHTTPSURL(
                XCTUnwrap(URL(string: value))
            ), value)
        }
    }
}
