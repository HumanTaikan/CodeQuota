import XCTest
@testable import CodeQuota

final class OAuthCredentialsTests: XCTestCase {
    
    // MARK: - isExpired
    
    func testIsExpired_pastDate_returnsTrue() {
        let creds = OAuthCredentials(
            accessToken: "test-token",
            refreshToken: "test-refresh",
            expiresAt: Date().addingTimeInterval(-60) // 1 minute ago
        )
        XCTAssertTrue(creds.isExpired)
    }
    
    func testIsExpired_futureDate_returnsFalse() {
        let creds = OAuthCredentials(
            accessToken: "test-token",
            refreshToken: "test-refresh",
            expiresAt: Date().addingTimeInterval(3600) // 1 hour from now
        )
        XCTAssertFalse(creds.isExpired)
    }
    
    func testIsExpired_exactlyNow_returnsTrue() {
        // Date() >= expiresAt when they're the same
        let now = Date()
        let creds = OAuthCredentials(
            accessToken: "test-token",
            refreshToken: "test-refresh",
            expiresAt: now
        )
        // By the time we check, Date() >= now is true
        XCTAssertTrue(creds.isExpired)
    }
    
    // MARK: - Codable
    
    func testCodable_roundTrip() throws {
        let original = OAuthCredentials(
            accessToken: "access-123",
            refreshToken: "refresh-456",
            expiresAt: Date(timeIntervalSince1970: 1700000000)
        )
        
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(OAuthCredentials.self, from: data)
        
        XCTAssertEqual(decoded.accessToken, original.accessToken)
        XCTAssertEqual(decoded.refreshToken, original.refreshToken)
        XCTAssertEqual(decoded.expiresAt, original.expiresAt)
    }

    // MARK: - init(tokenResponse:)

    func testTokenResponse_readsTokensAndLifetime() {
        let now = Date(timeIntervalSince1970: 1700000000)
        let creds = OAuthCredentials(
            tokenResponse: ["access_token": "a", "refresh_token": "r", "expires_in": 28800],
            now: now
        )
        XCTAssertEqual(creds?.accessToken, "a")
        XCTAssertEqual(creds?.refreshToken, "r")
        XCTAssertEqual(creds?.expiresAt, now.addingTimeInterval(28800))
    }

    func testTokenResponse_missingLifetime_defaultsToOneHour() {
        let now = Date(timeIntervalSince1970: 1700000000)
        let creds = OAuthCredentials(tokenResponse: ["access_token": "a", "refresh_token": "r"], now: now)
        XCTAssertEqual(creds?.expiresAt, now.addingTimeInterval(3600))
    }

    func testTokenResponse_missingRefreshToken_usesFallback() {
        let creds = OAuthCredentials(tokenResponse: ["access_token": "a"], fallbackRefreshToken: "old")
        XCTAssertEqual(creds?.refreshToken, "old")
    }

    func testTokenResponse_missingRefreshTokenWithoutFallback_returnsNil() {
        XCTAssertNil(OAuthCredentials(tokenResponse: ["access_token": "a"]))
    }

    func testTokenResponse_missingAccessToken_returnsNil() {
        XCTAssertNil(OAuthCredentials(tokenResponse: ["refresh_token": "r"], fallbackRefreshToken: "old"))
    }
}
