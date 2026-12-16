import Foundation
import SwiftUI

enum Provider: String, Codable {
    case claude
}

struct Account: Codable, Identifiable, Equatable {
    let id: UUID
    let provider: Provider
    var autoLabel: String
    var customLabel: String?
    var detail: String?
    var identity: String?
    var colorIndex: Int?

    var label: String {
        customLabel ?? autoLabel
    }

    var color: Color {
        AccountPalette.color(at: colorIndex)
    }

    // "label" is the key the first multi-account build stored the automatic label under.
    private enum CodingKeys: String, CodingKey {
        case id, provider, customLabel, detail, identity, colorIndex
        case autoLabel = "label"
    }

    init(id: UUID = UUID(), provider: Provider, autoLabel: String,
         customLabel: String? = nil, detail: String? = nil, identity: String? = nil, colorIndex: Int? = nil) {
        self.id = id
        self.provider = provider
        self.autoLabel = autoLabel
        self.customLabel = customLabel
        self.detail = detail
        self.identity = identity
        self.colorIndex = colorIndex
    }

    mutating func apply(_ profile: AnthropicProfile) {
        autoLabel = profile.autoLabel
        detail = profile.detail
        identity = profile.identity
    }
}

// Chosen apart from the green, yellow and red of the usage dots.
enum AccountPalette {
    static let colors: [Color] = [
        Color(red: 0.49, green: 0.42, blue: 0.96),
        Color(red: 0.25, green: 0.56, blue: 1.0),
        Color(red: 0.96, green: 0.38, blue: 0.70),
        Color(red: 0.20, green: 0.78, blue: 0.86),
    ]

    static func color(at index: Int?) -> Color {
        colors[(index ?? 0) % colors.count]
    }

    static func firstFreeIndex(among accounts: [Account]) -> Int {
        let used = Set(accounts.compactMap(\.colorIndex))
        return (0...used.count).first { !used.contains($0) } ?? used.count
    }
}

struct MetricID: Hashable, Codable {
    let accountID: UUID
    let key: String
}

struct UsageMetric: Equatable, Codable {
    let key: String
    let bucket: UsageBucket
}

enum MetricKey {
    static let fiveHour = "five_hour"
    static let weeklyAll = "weekly_all"
    private static let weeklyScopedPrefix = "weekly_scoped:"

    static func weeklyScoped(model: String) -> String {
        weeklyScopedPrefix + model
    }

    static func scopedModel(of key: String) -> String? {
        guard key.hasPrefix(weeklyScopedPrefix) else { return nil }
        return String(key.dropFirst(weeklyScopedPrefix.count))
    }

    static func title(of key: String) -> String {
        switch key {
        case fiveHour: return "5-Hour Session"
        case weeklyAll: return "Weekly All Models"
        default: return scopedModel(of: key).map { "Weekly \($0)" } ?? key
        }
    }

    static func tileTitle(of key: String) -> String {
        switch key {
        case fiveHour: return "5-Hour Session"
        case weeklyAll: return "Weekly All"
        default: return scopedModel(of: key) ?? key
        }
    }

    static func icon(of key: String) -> String {
        switch key {
        case fiveHour: return "clock.fill"
        case weeklyAll: return "calendar"
        default: return "sparkles"
        }
    }
}
