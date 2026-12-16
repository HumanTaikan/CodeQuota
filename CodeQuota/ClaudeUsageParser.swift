import Foundation

// MARK: - Claude Usage Parser

/// Extracts Claude usage parsing logic into a standalone, testable struct.
/// All methods are pure functions with no side effects.
struct ClaudeUsageParser {
    
    // MARK: - Date Formatters
    
    static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    
    static let isoFormatterNoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    
    // MARK: - Public API
    
    enum ParseError: Error, Equatable {
        case invalidJSON
        case unrecognizedFormat(keys: [String])
    }
    
    private static let weeklyScopedKind = "weekly_scoped"
    private static let legacyScopedModel = "Fable"
    private static let emptyBucket = UsageBucket(percent: 0, resetAt: nil)

    /// Parse raw JSON data into the ordered usage metrics of one Claude account.
    static func parseResponse(_ data: Data) -> Result<[UsageMetric], ParseError> {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failure(.invalidJSON)
        }
        
        // Parse each usage bucket — try many possible key names
        let fiveHour = parseBucket(json, key: "five_hour")
            ?? parseBucket(json, key: "fiveHour")
            ?? parseBucket(json, key: "5_hour")
            ?? parseBucket(json, key: "short_term")
            ?? parseBucket(json, key: "shortTerm")
        
        let weeklyAll = parseBucket(json, key: "seven_day")
            ?? parseBucket(json, key: "seven_day_all")
            ?? parseBucket(json, key: "daily")
            ?? parseBucket(json, key: "sevenDayAll")
            ?? parseBucket(json, key: "7_day_all")
            ?? parseBucket(json, key: "long_term")
            ?? parseBucket(json, key: "longTerm")
            ?? parseBucket(json, key: "weekly")
        
        let scopedLimits = parseScopedWeeklyLimits(json)
        let weeklyScoped = scopedLimits.isEmpty ? parseLegacyScopedBucket(json) : scopedLimits

        if fiveHour == nil && weeklyAll == nil && weeklyScoped.isEmpty {
            return parseUnknownBuckets(json)
        }

        return .success([
            UsageMetric(key: MetricKey.fiveHour, bucket: fiveHour ?? emptyBucket),
            UsageMetric(key: MetricKey.weeklyAll, bucket: weeklyAll ?? emptyBucket),
        ] + weeklyScoped)
    }
    
    // MARK: - Bucket Parsing

    /// Parse every model-scoped weekly limit from the `limits` array, one metric per model.
    static func parseScopedWeeklyLimits(_ json: [String: Any]) -> [UsageMetric] {
        guard let limits = json["limits"] as? [[String: Any]] else { return [] }

        return limits.compactMap { limit in
            guard limit["kind"] as? String == weeklyScopedKind,
                  let scope = limit["scope"] as? [String: Any],
                  let model = scope["model"] as? [String: Any],
                  let modelName = model["display_name"] as? String,
                  let percent = limit["percent"] as? Double else { return nil }

            let bucket = UsageBucket(percent: clamp0100(percent), resetAt: parseDate(from: limit, key: "resets_at"))
            return UsageMetric(key: MetricKey.weeklyScoped(model: modelName), bucket: bucket)
        }
    }

    private static func parseLegacyScopedBucket(_ json: [String: Any]) -> [UsageMetric] {
        let bucket = parseBucket(json, key: "seven_day_fable")
            ?? parseBucket(json, key: "daily_fable")
            ?? parseBucket(json, key: "sevenDayFable")
            ?? parseBucket(json, key: "fable")
        guard let bucket = bucket else { return [] }
        return [UsageMetric(key: MetricKey.weeklyScoped(model: legacyScopedModel), bucket: bucket)]
    }

    private static func parseUnknownBuckets(_ json: [String: Any]) -> Result<[UsageMetric], ParseError> {
        let metrics = json.keys.sorted().compactMap { key -> UsageMetric? in
            guard let dict = json[key] as? [String: Any],
                  let bucket = parseBucketFromDict(dict) else { return nil }
            return UsageMetric(key: key, bucket: bucket)
        }
        return metrics.isEmpty ? .failure(.unrecognizedFormat(keys: json.keys.sorted())) : .success(metrics)
    }
    
    /// Try to parse a usage bucket from the JSON under a given key.
    /// Supports both nested object and flat key patterns.
    static func parseBucket(_ json: [String: Any], key: String) -> UsageBucket? {
        // Try as nested object
        if let bucket = json[key] as? [String: Any] {
            return parseBucketFromDict(bucket)
        }
        
        // Try as flat keys (e.g. "five_hour_utilization", "five_hour_reset_at")
        if let utilization = json["\(key)_utilization"] as? Double {
            let resetAt = parseDate(from: json, key: "\(key)_reset_at")
            return UsageBucket(percent: clamp0100(utilization), resetAt: resetAt)
        }
        
        return nil
    }
    
    /// Parse a usage bucket from a dictionary of values.
    static func parseBucketFromDict(_ dict: [String: Any]) -> UsageBucket? {
        let utilization = (dict["utilization"] as? Double)
            ?? (dict["usage"] as? Double)
            ?? (dict["percent"] as? Double).map { $0 / 100.0 }
            ?? (dict["value"] as? Double)
        
        guard let util = utilization else { return nil }
        
        let resetAt = parseDate(from: dict, key: "reset_at")
            ?? parseDate(from: dict, key: "resetAt")
            ?? parseDate(from: dict, key: "resets_at")
            ?? parseDate(from: dict, key: "reset")
            ?? parseDate(from: dict, key: "expires_at")
        
        return UsageBucket(percent: clamp0100(util), resetAt: resetAt)
    }
    
    // MARK: - Date Parsing
    
    /// Parse a date from a dictionary value, supporting ISO 8601 strings and Unix timestamps.
    static func parseDate(from dict: [String: Any], key: String) -> Date? {
        if let str = dict[key] as? String {
            return isoFormatter.date(from: str)
                ?? isoFormatterNoFrac.date(from: str)
        }
        if let ts = dict[key] as? TimeInterval {
            if ts > 1_000_000_000 {
                return Date(timeIntervalSince1970: ts)
            }
        }
        return nil
    }
    
    // MARK: - Utilities
    
    /// Clamp a value to the range [0, 100].
    static func clamp0100(_ v: Double) -> Double {
        min(max(v, 0), 100)
    }
}
