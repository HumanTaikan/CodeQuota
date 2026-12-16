import XCTest
@testable import CodeQuota

final class OAuthCallbackTests: XCTestCase {

    private func request(_ target: String, method: String = "GET") -> String {
        "\(method) \(target) HTTP/1.1\r\nHost: localhost:54321\r\nAccept: text/html\r\n\r\n"
    }

    func testParse_successfulCallback() {
        let parsed = OAuthCallback.parse(httpRequest: request("/callback?code=abc123&state=xyz"))
        XCTAssertEqual(parsed, .success(OAuthCallback(code: "abc123", state: "xyz")))
    }

    func testParse_decodesPercentEncodedValues() {
        let parsed = OAuthCallback.parse(httpRequest: request("/callback?code=a%2Bb&state=s%3D1"))
        XCTAssertEqual(parsed, .success(OAuthCallback(code: "a+b", state: "s=1")))
    }

    func testParse_deniedAuthorizationUsesDescription() {
        let parsed = OAuthCallback.parse(httpRequest: request("/callback?error=access_denied&error_description=User%20denied"))
        XCTAssertEqual(parsed, .failure(.authorizationDenied("User denied")))
    }

    func testParse_deniedAuthorizationWithoutDescription() {
        let parsed = OAuthCallback.parse(httpRequest: request("/callback?error=access_denied"))
        XCTAssertEqual(parsed, .failure(.authorizationDenied("access_denied")))
    }

    func testParse_missingState() {
        let parsed = OAuthCallback.parse(httpRequest: request("/callback?code=abc123"))
        XCTAssertEqual(parsed, .failure(.missingParameters))
    }

    func testParse_otherPathIsIgnored() {
        let parsed = OAuthCallback.parse(httpRequest: request("/favicon.ico"))
        XCTAssertEqual(parsed, .failure(.notTheCallbackPath))
    }

    func testParse_nonGetIsIgnored() {
        let parsed = OAuthCallback.parse(httpRequest: request("/callback?code=a&state=b", method: "POST"))
        XCTAssertEqual(parsed, .failure(.notTheCallbackPath))
    }

    func testParse_emptyRequestIsIgnored() {
        XCTAssertEqual(OAuthCallback.parse(httpRequest: ""), .failure(.notTheCallbackPath))
    }
}
