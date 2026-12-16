import Foundation
import Combine

// MARK: - Usage Data Models

func resetTimeString(until resetAt: Date?) -> String {
    guard let resetAt = resetAt else { return "--" }
    let seconds = Int(resetAt.timeIntervalSinceNow)
    if seconds <= 0 { return "now" }

    let days = seconds / 86400
    let hours = (seconds % 86400) / 3600
    let minutes = (seconds % 3600) / 60

    if days > 0 {
        return "\(days)d \(hours)h"
    } else if hours > 0 {
        return "\(hours)h \(minutes)m"
    } else {
        return "\(minutes)m"
    }
}

struct UsageBucket: Equatable, Codable {
    var percent: Double // 0.0 to 100.0
    var resetAt: Date?

    var timeRemainingString: String {
        resetTimeString(until: resetAt)
    }
}

enum UsageState: Equatable {
    case notConnected
    case loading
    case loaded([UsageMetric])
    case error(String)
}

// MARK: - Refresh Backoff

/// Computes the polling interval between usage refreshes.
/// Starts at `base`, doubles on failure up to `max`, and resets on success.
struct RefreshBackoff: Equatable {
    let base: TimeInterval
    let max: TimeInterval
    private(set) var interval: TimeInterval

    init(base: TimeInterval, max: TimeInterval) {
        self.base = base
        self.max = max
        self.interval = base
    }

    mutating func reset() {
        interval = base
    }

    mutating func increase() {
        interval = Swift.min(interval * 2, max)
    }

    mutating func apply(retryAfter: TimeInterval?) {
        guard let retryAfter = retryAfter else {
            increase()
            return
        }
        interval = Swift.min(Swift.max(retryAfter, base), max)
    }
}

// MARK: - Account Session

class AccountSession: ObservableObject, Identifiable {
    private static let baseRefreshInterval: TimeInterval = 90
    private static let maxRefreshInterval: TimeInterval = 15 * 60
    private static let maxUnauthorizedRetries = 1
    private static let profileRefreshInterval: TimeInterval = 24 * 3600

    static func credentialsKey(for accountID: UUID) -> String {
        "anthropic_oauth_credentials.\(accountID.uuidString)"
    }

    static func cachedUsageKey(for accountID: UUID) -> String {
        "claude_last_known_usage.\(accountID.uuidString)"
    }

    @Published private(set) var account: Account {
        didSet { onAccountChange?() }
    }
    let id: UUID
    var onAccountChange: (() -> Void)?

    @Published private(set) var isConnected: Bool = false
    @Published var state: UsageState = .notConnected
    @Published var lastUpdateText: String = "never"
    @Published var debugLog: String = ""

    private let defaults: UserDefaults
    private var credentials: OAuthCredentials?
    private var lastUpdateTime: Date?
    private var refreshTimer: Timer?
    private var textTimer: Timer?
    private var backoff = RefreshBackoff(base: baseRefreshInterval, max: maxRefreshInterval)
    private var retryCount = 0
    private var lastProfileFetch: Date?

    init(account: Account, defaults: UserDefaults) {
        self.account = account
        self.id = account.id
        self.defaults = defaults
        loadCredentials()
        if let cached = loadCachedUsage() {
            state = .loaded(cached)
        }
    }

    // MARK: - Connection

    func connect(with newCredentials: OAuthCredentials) {
        credentials = newCredentials
        isConnected = true
        saveCredentials()
    }

    func apply(_ profile: AnthropicProfile) {
        account.apply(profile)
        lastProfileFetch = Date()
    }

    func rename(to customLabel: String?) {
        account.customLabel = customLabel
    }

    func forget() {
        refreshTimer?.invalidate()
        textTimer?.invalidate()
        dropCredentials()
        defaults.removeObject(forKey: Self.cachedUsageKey(for: account.id))
    }

    private func dropCredentials() {
        credentials = nil
        isConnected = false
        defaults.removeObject(forKey: Self.credentialsKey(for: account.id))
    }

    // MARK: - Persistence

    private func saveCredentials() {
        guard let data = try? JSONEncoder().encode(credentials) else { return }
        defaults.set(data, forKey: Self.credentialsKey(for: account.id))
    }

    private func loadCredentials() {
        guard let data = defaults.data(forKey: Self.credentialsKey(for: account.id)),
              let stored = try? JSONDecoder().decode(OAuthCredentials.self, from: data) else { return }
        credentials = stored
        isConnected = true
    }

    private func loadCachedUsage() -> [UsageMetric]? {
        guard let data = defaults.data(forKey: Self.cachedUsageKey(for: account.id)) else { return nil }
        return try? JSONDecoder().decode([UsageMetric].self, from: data)
    }

    private func cacheUsage(_ metrics: [UsageMetric]) {
        guard let data = try? JSONEncoder().encode(metrics) else { return }
        defaults.set(data, forKey: Self.cachedUsageKey(for: account.id))
    }

    private func log(_ msg: String) {
        let ts = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        let line = "[\(ts)] [\(account.label)] \(msg)"
        print(line)
        DispatchQueue.main.async {
            self.debugLog += line + "\n"
            // Keep only the last 2000 chars
            if self.debugLog.count > 2000 {
                self.debugLog = String(self.debugLog.suffix(2000))
            }
        }
    }

    // MARK: - Token

    private func refreshAccessToken(completion: @escaping (Bool) -> Void) {
        guard let current = credentials else {
            completion(false)
            return
        }
        AnthropicOAuthFlow.refreshCredentials(using: current.refreshToken) { [weak self] refreshed in
            guard let self = self else {
                completion(false)
                return
            }
            guard let refreshed = refreshed else {
                self.dropCredentials()
                completion(false)
                return
            }
            self.credentials = refreshed
            self.saveCredentials()
            completion(true)
        }
    }

    private func getValidAccessToken(completion: @escaping (String?) -> Void) {
        guard let current = credentials else {
            completion(nil)
            return
        }
        guard current.isExpired else {
            completion(current.accessToken)
            return
        }
        refreshAccessToken { [weak self] success in
            completion(success ? self?.credentials?.accessToken : nil)
        }
    }

    // MARK: - Polling

    func startAutoRefresh() {
        textTimer?.invalidate()
        backoff.reset()
        scheduleRefreshTimer()

        // Update "updated X ago" text every second
        textTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.updateLastUpdateText()
        }

        // Initial refresh
        refresh()
    }

    private func scheduleRefreshTimer() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: backoff.interval, repeats: false) { [weak self] _ in
            self?.refresh()
        }
    }

    private func resetBackoff() {
        backoff.reset()
        scheduleRefreshTimer()
    }

    private func increaseBackoff() {
        backoff.increase()
        log("backoff: next refresh in \(Int(backoff.interval))s")
        scheduleRefreshTimer()
    }

    private func backOff(retryAfter: TimeInterval?) {
        backoff.apply(retryAfter: retryAfter)
        log("backoff: next refresh in \(Int(backoff.interval))s")
        scheduleRefreshTimer()
    }

    private func retryAfterSeconds(from response: HTTPURLResponse?) -> TimeInterval? {
        guard let response = response else { return nil }
        let headers = response.allHeaderFields
        guard let raw = (headers["Retry-After"] ?? headers["retry-after"]) as? String,
              let seconds = TimeInterval(raw.trimmingCharacters(in: .whitespaces)) else { return nil }
        return seconds
    }

    func refresh() {
        guard isConnected else {
            state = .notConnected
            scheduleRefreshTimer()
            return
        }

        // Keep showing existing data while refreshing
        if case .loaded = state {} else {
            state = .loading
        }

        log("refresh: getting valid access token...")

        getValidAccessToken { [weak self] (token: String?) in
            guard let self = self else { return }
            guard let token = token else {
                self.log("refresh: no valid token returned")
                DispatchQueue.main.async {
                    self.state = .error("Session expired. Please reconnect in Settings.")
                }
                return
            }
            self.log("refresh: got token (\(token.prefix(8))...), fetching usage")
            self.fetchUsage(accessToken: token)
            self.refreshProfileIfStale(accessToken: token)
        }
    }

    // The plan behind the automatic label can change (Pro to Max) without a new sign-in.
    private func refreshProfileIfStale(accessToken: String) {
        if let lastFetch = lastProfileFetch, Date().timeIntervalSince(lastFetch) < Self.profileRefreshInterval {
            return
        }
        lastProfileFetch = Date()
        AnthropicProfile.fetch(accessToken: accessToken) { [weak self] profile in
            guard let profile = profile else { return }
            self?.account.apply(profile)
        }
    }

    private func fetchUsage(accessToken: String) {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        request.httpMethod = "GET"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            DispatchQueue.main.async {
                self?.handleUsageResponse(data: data, response: response as? HTTPURLResponse, error: error)
            }
        }.resume()
    }

    private func handleUsageResponse(data: Data?, response: HTTPURLResponse?, error: Error?) {
        if let error = error {
            log("fetchUsage: network error: \(error.localizedDescription)")
            state = .error("Network error: \(error.localizedDescription)")
            increaseBackoff()
            return
        }

        let statusCode = response?.statusCode ?? 0
        log("fetchUsage: HTTP \(statusCode)")

        guard let data = data else {
            log("fetchUsage: no data")
            state = .error("No data received.")
            increaseBackoff()
            return
        }

        let body = String(data: data, encoding: .utf8) ?? "(binary)"
        log("fetchUsage: body=\(body.prefix(500))")

        switch statusCode {
        case 401:
            handleUnauthorized(body: body)
        case 429:
            handleRateLimited(response: response)
        case 200..<300:
            retryCount = 0
            parseUsageResponse(data)
            resetBackoff()
        default:
            log("fetchUsage: HTTP \(statusCode) body=\(body.prefix(200))")
            state = .error("Server error (HTTP \(statusCode))")
            increaseBackoff()
        }
    }

    private func handleUnauthorized(body: String) {
        guard retryCount < Self.maxUnauthorizedRetries else {
            retryCount = 0
            log("fetchUsage: 401 after max retries. body=\(body.prefix(200))")
            state = .error("Authentication failed. Please reconnect in Settings.")
            return
        }
        retryCount += 1
        log("fetchUsage: 401, attempting token refresh (retry \(retryCount)/\(Self.maxUnauthorizedRetries))")
        refreshAccessToken { [weak self] success in
            guard let self = self else { return }
            if success {
                self.log("fetchUsage: token refreshed, retrying")
                self.refresh()
            } else {
                self.log("fetchUsage: token refresh failed")
                self.retryCount = 0
                self.state = .error("Session expired. Please reconnect in Settings.")
            }
        }
    }

    // A 429 is transient rate limiting: keep the last known usage on screen instead of an error.
    private func handleRateLimited(response: HTTPURLResponse?) {
        log("fetchUsage: 429 RATE LIMITED")
        let retryAfter = retryAfterSeconds(from: response)
        if let retryAfter = retryAfter {
            log("fetchUsage: 429 Retry-After=\(retryAfter)s")
        }
        if case .loaded = state {
            log("fetchUsage: 429 - keeping previous usage data")
        } else {
            state = .error("Rate limited. Please wait and try again.")
        }
        backOff(retryAfter: retryAfter)
    }

    private func parseUsageResponse(_ data: Data) {
        switch ClaudeUsageParser.parseResponse(data) {
        case .success(let metrics):
            log("parseUsage: success! " + metrics.map { "\($0.key)=\($0.bucket.percent)%" }.joined(separator: " "))
            state = .loaded(metrics)
            cacheUsage(metrics)
            lastUpdateTime = Date()
            lastUpdateText = "just now"
        case .failure(.invalidJSON):
            log("parseUsage: response is not a JSON object")
            state = .error("Invalid response format.")
        case .failure(.unrecognizedFormat(let keys)):
            log("parseUsage: no known keys matched")
            state = .error("Unrecognized usage format. Keys: \(keys.joined(separator: ", "))")
        }
    }

    private func updateLastUpdateText() {
        guard let lastUpdateTime = lastUpdateTime else {
            lastUpdateText = "never"
            return
        }

        let seconds = Int(Date().timeIntervalSince(lastUpdateTime))

        if seconds < 5 {
            lastUpdateText = "just now"
        } else if seconds < 60 {
            lastUpdateText = "\(seconds)s ago"
        } else if seconds < 3600 {
            lastUpdateText = "\(seconds / 60)m ago"
        } else {
            lastUpdateText = "\(seconds / 3600)h ago"
        }
    }

    deinit {
        refreshTimer?.invalidate()
        textTimer?.invalidate()
    }
}
