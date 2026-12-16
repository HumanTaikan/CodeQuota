import Foundation

enum LegacyDefaultsMigration {
    static let credentialsKey = "anthropic_oauth_credentials"
    static let cachedUsageKey = "claude_last_known_usage"
    static let hiddenMetricsKey = "hidden_metrics"

    private static let fableWeeklyKey = MetricKey.weeklyScoped(model: "Fable")
    private static let metricKeysByLegacyName = [
        "claude_5hour": MetricKey.fiveHour,
        "claude_weekly_all": MetricKey.weeklyAll,
        "claude_weekly_fable": fableWeeklyKey,
    ]

    private struct LegacyClaudeUsage: Decodable {
        let fiveHour: UsageBucket
        let dailyAllModels: UsageBucket
        let dailyFable: UsageBucket

        var metrics: [UsageMetric] {
            [
                UsageMetric(key: MetricKey.fiveHour, bucket: fiveHour),
                UsageMetric(key: MetricKey.weeklyAll, bucket: dailyAllModels),
                UsageMetric(key: LegacyDefaultsMigration.fableWeeklyKey, bucket: dailyFable),
            ]
        }
    }

    static func run(defaults: UserDefaults) {
        if let credentials = defaults.data(forKey: credentialsKey) {
            migrateClaudeAccount(credentials: credentials, defaults: defaults)
        }
        [credentialsKey, cachedUsageKey, hiddenMetricsKey].forEach { defaults.removeObject(forKey: $0) }
    }

    private static func migrateClaudeAccount(credentials: Data, defaults: UserDefaults) {
        let account = Account(provider: .claude, autoLabel: AccountStore.defaultClaudeLabel)
        AccountStore.saveAccounts(AccountStore.loadAccounts(from: defaults) + [account], to: defaults)
        defaults.set(credentials, forKey: AccountSession.credentialsKey(for: account.id))

        if let data = defaults.data(forKey: cachedUsageKey),
           let legacyUsage = try? JSONDecoder().decode(LegacyClaudeUsage.self, from: data),
           let migratedUsage = try? JSONEncoder().encode(legacyUsage.metrics) {
            defaults.set(migratedUsage, forKey: AccountSession.cachedUsageKey(for: account.id))
        }

        let hiddenNames = Set(defaults.stringArray(forKey: hiddenMetricsKey) ?? [])
        let pinnedKeys = metricKeysByLegacyName.filter { !hiddenNames.contains($0.key) }.values
        MenuBarSettings(defaults: defaults).pinnedMetrics = Set(pinnedKeys.map { MetricID(accountID: account.id, key: $0) })
    }
}
