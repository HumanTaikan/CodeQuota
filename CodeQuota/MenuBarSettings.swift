import Foundation

class MenuBarSettings: ObservableObject {
    static let shared = MenuBarSettings()

    static let pinnedKey = "pinned_metrics"
    static let showResetTimeKey = "show_reset_time"

    let defaults: UserDefaults

    @Published var showResetTime: Bool {
        didSet {
            defaults.set(showResetTime, forKey: Self.showResetTimeKey)
        }
    }

    @Published var pinnedMetrics: Set<MetricID> {
        didSet {
            guard let data = try? JSONEncoder().encode(Array(pinnedMetrics)) else { return }
            defaults.set(data, forKey: Self.pinnedKey)
        }
    }

    private convenience init() {
        self.init(defaults: .standard)
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults

        if let data = defaults.data(forKey: Self.pinnedKey),
           let pinned = try? JSONDecoder().decode([MetricID].self, from: data) {
            pinnedMetrics = Set(pinned)
        } else {
            pinnedMetrics = []
        }

        // Default to true if never set
        if defaults.object(forKey: Self.showResetTimeKey) != nil {
            showResetTime = defaults.bool(forKey: Self.showResetTimeKey)
        } else {
            showResetTime = true
        }
    }

    func isPinned(_ metric: MetricID) -> Bool {
        pinnedMetrics.contains(metric)
    }

    func pin(_ metric: MetricID) {
        pinnedMetrics.insert(metric)
    }

    func togglePin(_ metric: MetricID) {
        if !pinnedMetrics.contains(metric) {
            pinnedMetrics.insert(metric)
        } else if pinnedMetrics.count > 1 {
            pinnedMetrics.remove(metric)
        }
    }

    func unpinAll(of accountID: UUID) {
        pinnedMetrics = pinnedMetrics.filter { $0.accountID != accountID }
    }
}
