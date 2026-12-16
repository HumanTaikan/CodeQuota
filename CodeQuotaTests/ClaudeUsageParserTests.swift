import XCTest
@testable import CodeQuota

final class ClaudeUsageParserTests: XCTestCase {
    
    // MARK: - Helpers
    
    private func jsonData(_ dict: [String: Any]) -> Data {
        try! JSONSerialization.data(withJSONObject: dict)
    }
    
    // MARK: - clamp0100
    
    func testClamp0100_normalValue() {
        XCTAssertEqual(ClaudeUsageParser.clamp0100(50), 50)
    }
    
    func testClamp0100_negativeValue() {
        XCTAssertEqual(ClaudeUsageParser.clamp0100(-10), 0)
    }
    
    func testClamp0100_overflowValue() {
        XCTAssertEqual(ClaudeUsageParser.clamp0100(150), 100)
    }
    
    func testClamp0100_zeroValue() {
        XCTAssertEqual(ClaudeUsageParser.clamp0100(0), 0)
    }
    
    func testClamp0100_hundredValue() {
        XCTAssertEqual(ClaudeUsageParser.clamp0100(100), 100)
    }
    
    // MARK: - parseDate
    
    func testParseDate_iso8601WithFractionalSeconds() {
        let dict: [String: Any] = ["reset_at": "2025-06-15T12:30:00.000Z"]
        let date = ClaudeUsageParser.parseDate(from: dict, key: "reset_at")
        XCTAssertNotNil(date)
    }
    
    func testParseDate_iso8601WithoutFractionalSeconds() {
        let dict: [String: Any] = ["reset_at": "2025-06-15T12:30:00Z"]
        let date = ClaudeUsageParser.parseDate(from: dict, key: "reset_at")
        XCTAssertNotNil(date)
    }
    
    func testParseDate_unixTimestamp() {
        let timestamp: TimeInterval = 1750000000 // Well above 1 billion
        let dict: [String: Any] = ["reset_at": timestamp]
        let date = ClaudeUsageParser.parseDate(from: dict, key: "reset_at")
        XCTAssertNotNil(date)
        XCTAssertEqual(date, Date(timeIntervalSince1970: timestamp))
    }
    
    func testParseDate_smallTimestamp_ignored() {
        // Timestamps below 1 billion are ignored (not a valid epoch)
        let dict: [String: Any] = ["reset_at": 100.0]
        let date = ClaudeUsageParser.parseDate(from: dict, key: "reset_at")
        XCTAssertNil(date)
    }
    
    func testParseDate_missingKey() {
        let dict: [String: Any] = ["other_key": "2025-06-15T12:30:00Z"]
        let date = ClaudeUsageParser.parseDate(from: dict, key: "reset_at")
        XCTAssertNil(date)
    }
    
    func testParseDate_invalidString() {
        let dict: [String: Any] = ["reset_at": "not-a-date"]
        let date = ClaudeUsageParser.parseDate(from: dict, key: "reset_at")
        XCTAssertNil(date)
    }
    
    // MARK: - parseBucketFromDict
    
    func testParseBucketFromDict_utilizationKey() {
        let dict: [String: Any] = ["utilization": 0.75, "reset_at": "2025-06-15T12:30:00Z"]
        let bucket = ClaudeUsageParser.parseBucketFromDict(dict)
        XCTAssertNotNil(bucket)
        XCTAssertEqual(bucket?.percent, 0.75)
        XCTAssertNotNil(bucket?.resetAt)
    }
    
    func testParseBucketFromDict_usageKey() {
        let dict: [String: Any] = ["usage": 45.5]
        let bucket = ClaudeUsageParser.parseBucketFromDict(dict)
        XCTAssertNotNil(bucket)
        XCTAssertEqual(bucket?.percent, 45.5)
    }
    
    func testParseBucketFromDict_percentKey_dividedBy100() {
        // "percent" values are divided by 100 (mapping from 0-10000 to 0-100 range)
        let dict: [String: Any] = ["percent": 7500.0]
        let bucket = ClaudeUsageParser.parseBucketFromDict(dict)
        XCTAssertNotNil(bucket)
        XCTAssertEqual(bucket?.percent, 75.0)
    }
    
    func testParseBucketFromDict_valueKey() {
        let dict: [String: Any] = ["value": 33.0]
        let bucket = ClaudeUsageParser.parseBucketFromDict(dict)
        XCTAssertNotNil(bucket)
        XCTAssertEqual(bucket?.percent, 33.0)
    }
    
    func testParseBucketFromDict_noUtilization_returnsNil() {
        let dict: [String: Any] = ["name": "test"]
        let bucket = ClaudeUsageParser.parseBucketFromDict(dict)
        XCTAssertNil(bucket)
    }
    
    func testParseBucketFromDict_triesMultipleResetKeys() {
        // Should find reset date under "resetAt" key
        let dict: [String: Any] = ["utilization": 0.5, "resetAt": "2025-06-15T12:30:00Z"]
        let bucket = ClaudeUsageParser.parseBucketFromDict(dict)
        XCTAssertNotNil(bucket?.resetAt)
        
        // Should find reset date under "resets_at" key
        let dict2: [String: Any] = ["utilization": 0.5, "resets_at": "2025-06-15T12:30:00Z"]
        let bucket2 = ClaudeUsageParser.parseBucketFromDict(dict2)
        XCTAssertNotNil(bucket2?.resetAt)
        
        // Should find reset date under "expires_at" key
        let dict3: [String: Any] = ["utilization": 0.5, "expires_at": "2025-06-15T12:30:00Z"]
        let bucket3 = ClaudeUsageParser.parseBucketFromDict(dict3)
        XCTAssertNotNil(bucket3?.resetAt)
    }
    
    // MARK: - parseBucket (nested vs flat)
    
    func testParseBucket_nestedObject() {
        let json: [String: Any] = [
            "five_hour": ["utilization": 0.65, "reset_at": "2025-06-15T12:30:00Z"]
        ]
        let bucket = ClaudeUsageParser.parseBucket(json, key: "five_hour")
        XCTAssertNotNil(bucket)
        XCTAssertEqual(bucket?.percent, 0.65)
    }
    
    func testParseBucket_flatKeys() {
        let json: [String: Any] = [
            "five_hour_utilization": 0.42,
            "five_hour_reset_at": "2025-06-15T12:30:00Z"
        ]
        let bucket = ClaudeUsageParser.parseBucket(json, key: "five_hour")
        XCTAssertNotNil(bucket)
        XCTAssertEqual(bucket?.percent, 0.42)
    }
    
    func testParseBucket_missingKey_returnsNil() {
        let json: [String: Any] = ["unrelated": 123]
        let bucket = ClaudeUsageParser.parseBucket(json, key: "five_hour")
        XCTAssertNil(bucket)
    }
    
    // MARK: - parseResponse (full JSON)

    private func parsedMetrics(_ dict: [String: Any], file: StaticString = #filePath, line: UInt = #line) -> [UsageMetric] {
        switch ClaudeUsageParser.parseResponse(jsonData(dict)) {
        case .success(let metrics):
            return metrics
        case .failure(let error):
            XCTFail("Expected success, got failure: \(error)", file: file, line: line)
            return []
        }
    }

    private func percent(_ metrics: [UsageMetric], _ key: String) -> Double? {
        metrics.first { $0.key == key }?.bucket.percent
    }

    private let fableKey = MetricKey.weeklyScoped(model: "Fable")
    
    func testParseResponse_wellFormedNestedResponse() {
        let metrics = parsedMetrics([
            "five_hour": ["utilization": 0.25, "reset_at": "2025-06-15T12:30:00Z"],
            "seven_day": ["utilization": 0.50],
            "seven_day_fable": ["utilization": 0.10]
        ])

        XCTAssertEqual(metrics.map(\.key), [MetricKey.fiveHour, MetricKey.weeklyAll, fableKey])
        XCTAssertEqual(percent(metrics, MetricKey.fiveHour), 0.25)
        XCTAssertEqual(percent(metrics, MetricKey.weeklyAll), 0.50)
        XCTAssertEqual(percent(metrics, fableKey), 0.10)
        XCTAssertNotNil(metrics.first?.bucket.resetAt)
    }
    
    func testParseResponse_alternativeKeyNames() {
        let metrics = parsedMetrics([
            "short_term": ["utilization": 0.30],
            "long_term": ["utilization": 0.60],
            "fable": ["utilization": 0.15]
        ])

        XCTAssertEqual(percent(metrics, MetricKey.fiveHour), 0.30)
        XCTAssertEqual(percent(metrics, MetricKey.weeklyAll), 0.60)
        XCTAssertEqual(percent(metrics, fableKey), 0.15)
    }
    
    func testParseResponse_camelCaseKeys() {
        let metrics = parsedMetrics([
            "fiveHour": ["utilization": 0.20],
            "sevenDayAll": ["utilization": 0.40],
            "sevenDayFable": ["utilization": 0.05]
        ])

        XCTAssertEqual(percent(metrics, MetricKey.fiveHour), 0.20)
        XCTAssertEqual(percent(metrics, MetricKey.weeklyAll), 0.40)
        XCTAssertEqual(percent(metrics, fableKey), 0.05)
    }
    
    func testParseResponse_partialKeys_sessionAndWeeklyDefaultToZero_noScopedMetric() {
        let metrics = parsedMetrics(["five_hour": ["utilization": 0.80]])

        XCTAssertEqual(metrics.map(\.key), [MetricKey.fiveHour, MetricKey.weeklyAll])
        XCTAssertEqual(percent(metrics, MetricKey.fiveHour), 0.80)
        XCTAssertEqual(percent(metrics, MetricKey.weeklyAll), 0)
    }
    
    func testParseResponse_invalidJSON_returnsFailure() {
        let data = "not json".data(using: .utf8)!
        let result = ClaudeUsageParser.parseResponse(data)
        
        switch result {
        case .success:
            XCTFail("Expected failure for invalid JSON")
        case .failure(let error):
            XCTAssertEqual(error, .invalidJSON)
        }
    }
    
    func testParseResponse_unrecognizedKeys_returnsFailure() {
        let data = jsonData(["foo": "bar", "baz": 123])
        let result = ClaudeUsageParser.parseResponse(data)
        
        switch result {
        case .success:
            XCTFail("Expected failure for unrecognized keys")
        case .failure(let error):
            if case .unrecognizedFormat(let keys) = error {
                XCTAssertTrue(keys.contains("foo"))
                XCTAssertTrue(keys.contains("baz"))
            } else {
                XCTFail("Expected unrecognizedFormat error")
            }
        }
    }
    
    func testParseResponse_dynamicFallback_keepsUnknownBucketKeysSorted() {
        let metrics = parsedMetrics([
            "gamma_bucket": ["utilization": 0.30],
            "alpha_bucket": ["utilization": 0.10],
            "beta_bucket": ["utilization": 0.20]
        ])

        XCTAssertEqual(metrics.map(\.key), ["alpha_bucket", "beta_bucket", "gamma_bucket"])
        XCTAssertEqual(metrics.map(\.bucket.percent), [0.10, 0.20, 0.30])
    }
    
    func testParseResponse_fableFromScopedWeeklyLimit() {
        let metrics = parsedMetrics([
            "five_hour": ["utilization": 25.0, "resets_at": "2026-07-22T11:59:59Z"],
            "seven_day": ["utilization": 79.0, "resets_at": "2026-07-23T01:00:00Z"],
            "seven_day_fable": NSNull(),
            "limits": [
                [
                    "kind": "session",
                    "group": "session",
                    "percent": 25,
                    "resets_at": "2026-07-22T11:59:59Z",
                    "scope": NSNull()
                ],
                [
                    "kind": "weekly_scoped",
                    "group": "weekly",
                    "percent": 96,
                    "resets_at": "2026-07-23T01:00:00Z",
                    "scope": ["model": ["id": NSNull(), "display_name": "Fable"], "surface": NSNull()]
                ]
            ]
        ])

        XCTAssertEqual(metrics.map(\.key), [MetricKey.fiveHour, MetricKey.weeklyAll, fableKey])
        XCTAssertEqual(percent(metrics, MetricKey.fiveHour), 25.0)
        XCTAssertEqual(percent(metrics, MetricKey.weeklyAll), 79.0)
        XCTAssertEqual(percent(metrics, fableKey), 96.0)
        XCTAssertNotNil(metrics.last?.bucket.resetAt)
    }

    func testParseResponse_oneMetricPerScopedModel_inResponseOrder() {
        let metrics = parsedMetrics([
            "five_hour": ["utilization": 10.0],
            "seven_day": ["utilization": 20.0],
            "limits": [
                ["kind": "weekly_scoped", "percent": 40, "scope": ["model": ["display_name": "Opus"]]],
                ["kind": "weekly_scoped", "percent": 96, "scope": ["model": ["display_name": "Fable"]]]
            ]
        ])

        XCTAssertEqual(metrics.map(\.key), [
            MetricKey.fiveHour,
            MetricKey.weeklyAll,
            MetricKey.weeklyScoped(model: "Opus"),
            fableKey,
        ])
        XCTAssertEqual(percent(metrics, MetricKey.weeklyScoped(model: "Opus")), 40)
    }

    func testParseResponse_scopedLimitsWin_overFlatFableKey() {
        let metrics = parsedMetrics([
            "five_hour": ["utilization": 10.0],
            "seven_day_fable": ["utilization": 5.0],
            "limits": [
                ["kind": "weekly_scoped", "percent": 96, "scope": ["model": ["display_name": "Fable"]]]
            ]
        ])

        XCTAssertEqual(metrics.filter { $0.key == fableKey }.count, 1)
        XCTAssertEqual(percent(metrics, fableKey), 96)
    }

    func testParseScopedWeeklyLimits_ignoresOtherKindsAndUnscopedEntries() {
        let json: [String: Any] = [
            "limits": [
                ["kind": "weekly_all", "percent": 50, "scope": NSNull()],
                ["kind": "session", "percent": 30, "scope": ["model": ["display_name": "Opus"]]],
                ["kind": "weekly_scoped", "percent": 70, "scope": ["model": NSNull(), "surface": "code"]]
            ]
        ]
        XCTAssertTrue(ClaudeUsageParser.parseScopedWeeklyLimits(json).isEmpty)
    }

    func testParseScopedWeeklyLimits_noLimitsArray_returnsEmpty() {
        XCTAssertTrue(ClaudeUsageParser.parseScopedWeeklyLimits(["five_hour": ["utilization": 1.0]]).isEmpty)
    }

    func testParseResponse_clampsValues() {
        let metrics = parsedMetrics(["five_hour": ["utilization": 150.0]])
        XCTAssertEqual(percent(metrics, MetricKey.fiveHour), 100)
    }
}
