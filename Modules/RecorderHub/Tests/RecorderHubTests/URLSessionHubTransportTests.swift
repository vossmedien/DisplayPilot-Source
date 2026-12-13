import Foundation
import XCTest
@testable import RecorderHub

final class URLSessionHubTransportTests: XCTestCase {
    func testURLSessionAdapterForwardsMethodAndHeadersAndNormalizesResponseHeaders() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SyntheticHubURLProtocol.self]
        let transport = URLSessionHubTransport(configuration: configuration)
        let request = HubHTTPRequest(
            method: .patch,
            url: try XCTUnwrap(URL(string: "https://synthetic.invalid/echo")),
            headers: ["X-Synthetic": "request-header"],
            body: Data("request-body".utf8),
            maximumResponseBytes: 1_024
        )

        let response = try await transport.execute(request)

        XCTAssertEqual(response.statusCode, 207)
        XCTAssertEqual(response.header("x-synthetic-response"), "present")
        XCTAssertEqual(String(data: response.body, encoding: .utf8), "PATCH|request-header")
    }

    func testURLSessionAdapterStopsStreamingAtConfiguredResponseLimit() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [SyntheticHubURLProtocol.self]
        let transport = URLSessionHubTransport(configuration: configuration)
        let request = HubHTTPRequest(
            method: .get,
            url: try XCTUnwrap(URL(string: "https://synthetic.invalid/oversize")),
            maximumResponseBytes: 4
        )

        do {
            _ = try await transport.execute(request)
            XCTFail("Expected response bound rejection")
        } catch {
            XCTAssertEqual(error as? HubTransportError, .responseTooLarge(limit: 4))
        }
    }
}

private final class SyntheticHubURLProtocol: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.host == "synthetic.invalid"
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let body: Data
        if url.path == "/oversize" {
            body = Data("12345".utf8)
        } else {
            // URLSession exposes an assigned `httpBody` to URLProtocol as an
            // internal stream, so this transport-level fixture verifies method
            // and header forwarding; bounded request bodies are covered by the
            // stateful TUS adapter tests.
            let value = [request.httpMethod ?? "", request.value(forHTTPHeaderField: "X-Synthetic") ?? ""]
                .joined(separator: "|")
            body = Data(value.utf8)
        }
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: 207,
            httpVersion: "HTTP/1.1",
            headerFields: [
                "Content-Length": String(body.count),
                "X-Synthetic-Response": "present"
            ]
        ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
