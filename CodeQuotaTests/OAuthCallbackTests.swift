import XCTest
@testable import CodeQuota

final class OAuthCallbackTests: XCTestCase {

    private let expectedState = "xyz"

    private func parse(_ target: String, method: String = "GET") -> Result<OAuthCallback, OAuthCallback.ParseError> {
        let request = "\(method) \(target) HTTP/1.1\r\nHost: localhost:54321\r\nAccept: text/html\r\n\r\n"
        return OAuthCallback.parse(httpRequest: request, expectedState: expectedState)
    }

    func testParse_successfulCallback() {
        XCTAssertEqual(parse("/callback?code=abc123&state=xyz"), .success(OAuthCallback(code: "abc123", state: "xyz")))
    }

    func testParse_decodesPercentEncodedCode() {
        XCTAssertEqual(parse("/callback?code=a%2Bb&state=xyz"), .success(OAuthCallback(code: "a+b", state: "xyz")))
    }

    func testParse_wrongStateIsIgnored() {
        XCTAssertEqual(parse("/callback?code=abc123&state=forged"), .failure(.ignored))
    }

    func testParse_missingStateIsIgnored() {
        XCTAssertEqual(parse("/callback?code=abc123"), .failure(.ignored))
    }

    func testParse_errorWithWrongStateIsIgnored() {
        XCTAssertEqual(parse("/callback?error=access_denied&state=forged"), .failure(.ignored))
    }

    func testParse_deniedAuthorizationUsesDescription() {
        XCTAssertEqual(parse("/callback?error=access_denied&error_description=User%20denied&state=xyz"),
                       .failure(.authorizationDenied("User denied")))
    }

    func testParse_deniedAuthorizationWithoutDescription() {
        XCTAssertEqual(parse("/callback?error=access_denied&state=xyz"), .failure(.authorizationDenied("access_denied")))
    }

    func testParse_missingCodeIsIgnored() {
        XCTAssertEqual(parse("/callback?state=xyz"), .failure(.ignored))
    }

    func testParse_otherPathIsIgnored() {
        XCTAssertEqual(parse("/favicon.ico"), .failure(.ignored))
    }

    func testParse_nonGetIsIgnored() {
        XCTAssertEqual(parse("/callback?code=a&state=xyz", method: "POST"), .failure(.ignored))
    }

    func testParse_emptyRequestIsIgnored() {
        XCTAssertEqual(OAuthCallback.parse(httpRequest: "", expectedState: expectedState), .failure(.ignored))
    }
}
