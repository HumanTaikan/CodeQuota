import XCTest
@testable import CodeQuota

final class MenuBarSettingsTests: XCTestCase {

    private var testDefaults: UserDefaults!
    private let accountID = UUID()
    private let otherAccountID = UUID()

    private var fiveHour: MetricID { MetricID(accountID: accountID, key: MetricKey.fiveHour) }
    private var weeklyAll: MetricID { MetricID(accountID: accountID, key: MetricKey.weeklyAll) }
    private var otherFiveHour: MetricID { MetricID(accountID: otherAccountID, key: MetricKey.fiveHour) }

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

    // MARK: - Defaults

    func testDefaultPinnedMetrics_isEmpty() {
        let settings = MenuBarSettings(defaults: testDefaults)
        XCTAssertTrue(settings.pinnedMetrics.isEmpty)
    }

    func testDefaultShowResetTime_isTrue() {
        let settings = MenuBarSettings(defaults: testDefaults)
        XCTAssertTrue(settings.showResetTime)
    }

    // MARK: - Persistence

    func testShowResetTime_persistsToDefaults() {
        let settings = MenuBarSettings(defaults: testDefaults)
        settings.showResetTime = false

        XCTAssertFalse(testDefaults.bool(forKey: MenuBarSettings.showResetTimeKey))
    }

    func testPinnedMetrics_survivesReload() {
        let settings = MenuBarSettings(defaults: testDefaults)
        settings.pinnedMetrics = [fiveHour, weeklyAll]

        let reloaded = MenuBarSettings(defaults: testDefaults)
        XCTAssertEqual(reloaded.pinnedMetrics, [fiveHour, weeklyAll])
    }

    func testPinnedMetrics_unreadableData_startsEmpty() {
        testDefaults.set(Data("garbage".utf8), forKey: MenuBarSettings.pinnedKey)
        let settings = MenuBarSettings(defaults: testDefaults)
        XCTAssertTrue(settings.pinnedMetrics.isEmpty)
    }

    // MARK: - Pinning

    func testPin_addsMetric() {
        let settings = MenuBarSettings(defaults: testDefaults)
        settings.pin(fiveHour)
        XCTAssertTrue(settings.isPinned(fiveHour))
        XCTAssertFalse(settings.isPinned(weeklyAll))
    }

    func testTogglePin_pinsUnpinnedMetric() {
        let settings = MenuBarSettings(defaults: testDefaults)
        settings.pinnedMetrics = [fiveHour]

        settings.togglePin(weeklyAll)
        XCTAssertTrue(settings.isPinned(weeklyAll))
    }

    func testTogglePin_unpinsPinnedMetric() {
        let settings = MenuBarSettings(defaults: testDefaults)
        settings.pinnedMetrics = [fiveHour, weeklyAll]

        settings.togglePin(weeklyAll)
        XCTAssertFalse(settings.isPinned(weeklyAll))
    }

    func testTogglePin_cannotUnpinLastPinnedMetric() {
        let settings = MenuBarSettings(defaults: testDefaults)
        settings.pinnedMetrics = [fiveHour]

        settings.togglePin(fiveHour)
        XCTAssertTrue(settings.isPinned(fiveHour))
    }

    func testUnpinAll_removesOnlyThatAccount() {
        let settings = MenuBarSettings(defaults: testDefaults)
        settings.pinnedMetrics = [fiveHour, weeklyAll, otherFiveHour]

        settings.unpinAll(of: accountID)
        XCTAssertEqual(settings.pinnedMetrics, [otherFiveHour])
    }

    // MARK: - MetricKey

    func testMetricKey_titles() {
        XCTAssertEqual(MetricKey.title(of: MetricKey.fiveHour), "5-Hour Session")
        XCTAssertEqual(MetricKey.title(of: MetricKey.weeklyAll), "Weekly All Models")
        XCTAssertEqual(MetricKey.title(of: MetricKey.weeklyScoped(model: "Fable")), "Weekly Fable")
        XCTAssertEqual(MetricKey.title(of: "alpha_bucket"), "alpha_bucket")
    }

    func testMetricKey_tileTitles() {
        XCTAssertEqual(MetricKey.tileTitle(of: MetricKey.weeklyAll), "Weekly All")
        XCTAssertEqual(MetricKey.tileTitle(of: MetricKey.weeklyScoped(model: "Opus")), "Opus")
    }

    func testMetricKey_scopedModel() {
        XCTAssertEqual(MetricKey.weeklyScoped(model: "Fable"), "weekly_scoped:Fable")
        XCTAssertEqual(MetricKey.scopedModel(of: "weekly_scoped:Fable"), "Fable")
        XCTAssertNil(MetricKey.scopedModel(of: MetricKey.fiveHour))
    }

    func testMetricID_codable() throws {
        let data = try JSONEncoder().encode(fiveHour)
        XCTAssertEqual(try JSONDecoder().decode(MetricID.self, from: data), fiveHour)
    }
}
