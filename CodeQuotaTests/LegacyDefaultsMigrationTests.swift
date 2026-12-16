import XCTest
@testable import CodeQuota

final class LegacyDefaultsMigrationTests: XCTestCase {

    private var testDefaults: UserDefaults!
    private let fableKey = MetricKey.weeklyScoped(model: "Fable")

    override func setUp() {
        super.setUp()
        testDefaults = UserDefaults(suiteName: "com.codequota.tests.\(name)")!
        testDefaults.removePersistentDomain(forName: "com.codequota.tests.\(name)")
    }

    override func tearDown() {
        testDefaults.removePersistentDomain(forName: "com.codequota.tests.\(name)")
        testDefaults = nil
        super.tearDown()
    }

    private func storeLegacyCredentials() throws -> Data {
        let creds = OAuthCredentials(accessToken: "a", refreshToken: "r", expiresAt: Date(timeIntervalSince1970: 1700000000))
        let data = try JSONEncoder().encode(creds)
        testDefaults.set(data, forKey: LegacyDefaultsMigration.credentialsKey)
        return data
    }

    private func storeLegacyUsage() {
        let bucket: (Double) -> [String: Any] = { ["percent": $0] }
        let legacy: [String: Any] = ["fiveHour": bucket(10), "dailyAllModels": bucket(20), "dailyFable": bucket(30)]
        let data = try! JSONSerialization.data(withJSONObject: legacy)
        testDefaults.set(data, forKey: LegacyDefaultsMigration.cachedUsageKey)
    }

    private func migratedAccount() throws -> Account {
        let accounts = AccountStore.loadAccounts(from: testDefaults)
        XCTAssertEqual(accounts.count, 1)
        return try XCTUnwrap(accounts.first)
    }

    // MARK: - Account and credentials

    func testRun_legacyCredentials_createClaudeAccountWithThem() throws {
        let legacyCredentials = try storeLegacyCredentials()

        LegacyDefaultsMigration.run(defaults: testDefaults)

        let account = try migratedAccount()
        XCTAssertEqual(account.provider, .claude)
        XCTAssertEqual(account.label, AccountStore.defaultClaudeLabel)
        XCTAssertEqual(testDefaults.data(forKey: AccountSession.credentialsKey(for: account.id)), legacyCredentials)
    }

    func testRun_noLegacyCredentials_createsNoAccount() {
        testDefaults.set(["claude_weekly_all"], forKey: LegacyDefaultsMigration.hiddenMetricsKey)

        LegacyDefaultsMigration.run(defaults: testDefaults)

        XCTAssertTrue(AccountStore.loadAccounts(from: testDefaults).isEmpty)
        XCTAssertNil(testDefaults.object(forKey: LegacyDefaultsMigration.hiddenMetricsKey))
    }

    func testRun_removesLegacyKeys_soASecondRunIsANoOp() throws {
        _ = try storeLegacyCredentials()
        storeLegacyUsage()
        testDefaults.set(["claude_weekly_all"], forKey: LegacyDefaultsMigration.hiddenMetricsKey)

        LegacyDefaultsMigration.run(defaults: testDefaults)
        LegacyDefaultsMigration.run(defaults: testDefaults)

        _ = try migratedAccount()
        XCTAssertNil(testDefaults.object(forKey: LegacyDefaultsMigration.credentialsKey))
        XCTAssertNil(testDefaults.object(forKey: LegacyDefaultsMigration.cachedUsageKey))
        XCTAssertNil(testDefaults.object(forKey: LegacyDefaultsMigration.hiddenMetricsKey))
    }

    // MARK: - Usage cache

    func testRun_legacyUsageCache_becomesTheAccountCache() throws {
        _ = try storeLegacyCredentials()
        storeLegacyUsage()

        LegacyDefaultsMigration.run(defaults: testDefaults)

        let account = try migratedAccount()
        let data = try XCTUnwrap(testDefaults.data(forKey: AccountSession.cachedUsageKey(for: account.id)))
        let metrics = try JSONDecoder().decode([UsageMetric].self, from: data)
        XCTAssertEqual(metrics.map(\.key), [MetricKey.fiveHour, MetricKey.weeklyAll, fableKey])
        XCTAssertEqual(metrics.map(\.bucket.percent), [10, 20, 30])
    }

    func testRun_migratedCache_isLoadedByTheSession() throws {
        _ = try storeLegacyCredentials()
        storeLegacyUsage()

        LegacyDefaultsMigration.run(defaults: testDefaults)

        let session = AccountSession(account: try migratedAccount(), defaults: testDefaults)
        XCTAssertTrue(session.isConnected)
        guard case .loaded(let metrics) = session.state else {
            return XCTFail("Expected the migrated cache to be loaded, got \(session.state)")
        }
        XCTAssertEqual(metrics.count, 3)
    }

    // MARK: - Hidden metrics become pinned metrics

    func testRun_nothingHidden_pinsAllThreeMetrics() throws {
        _ = try storeLegacyCredentials()

        LegacyDefaultsMigration.run(defaults: testDefaults)

        let account = try migratedAccount()
        let pinnedKeys = MenuBarSettings(defaults: testDefaults).pinnedMetrics.map(\.key)
        XCTAssertEqual(Set(pinnedKeys), [MetricKey.fiveHour, MetricKey.weeklyAll, fableKey])
        XCTAssertTrue(MenuBarSettings(defaults: testDefaults).pinnedMetrics.allSatisfy { $0.accountID == account.id })
    }

    func testRun_hiddenMetrics_areNotPinned() throws {
        _ = try storeLegacyCredentials()
        testDefaults.set(["claude_weekly_all", "claude_weekly_fable"], forKey: LegacyDefaultsMigration.hiddenMetricsKey)

        LegacyDefaultsMigration.run(defaults: testDefaults)

        let pinnedKeys = MenuBarSettings(defaults: testDefaults).pinnedMetrics.map(\.key)
        XCTAssertEqual(pinnedKeys, [MetricKey.fiveHour])
    }
}
