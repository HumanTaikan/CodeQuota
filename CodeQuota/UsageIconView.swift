import SwiftUI

struct UsageIconView: View {
    @ObservedObject var store: AccountStore
    @StateObject private var settings = MenuBarSettings.shared
    
    var body: some View {
        HStack(spacing: 8) {
            let metrics = visibleMetrics()

            if metrics.isEmpty {
                // Disconnected: logo + "!"
                Image("MenuBarIcon")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: 16)

                Text("!")
                    .font(.system(size: 14, weight: .bold))
            } else {
                ForEach(metrics) { entry in
                    HStack(spacing: 4) {
                        if let marker = entry.accountMarker {
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(marker)
                                .frame(width: 3, height: 12)
                        }

                        Circle()
                            .fill(color(for: entry.percent))
                            .frame(width: 8, height: 8)

                        Text(String(format: "%.0f%%", entry.percent))
                            .font(.system(size: 12, weight: .medium))

                        if settings.showResetTime, entry.showsResetTime {
                            Text(resetTimeString(until: entry.resetAt))
                                .font(.system(size: 11))
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 4)
        .fixedSize()
    }

    private struct MetricReading: Identifiable {
        let metric: MetricID
        let percent: Double
        let resetAt: Date?
        // Metrics sharing an account and reset time show a single timer, after the last of the group.
        let showsResetTime: Bool
        // Set on the first reading of each account, only when several accounts share the menu bar.
        var accountMarker: Color?

        var id: MetricID { metric }
    }

    private func visibleMetrics() -> [MetricReading] {
        let readings = groupedReadings()
        let accountIDs = readings.map(\.metric.accountID)
        guard Set(accountIDs).count > 1 else { return readings }

        return readings.enumerated().map { index, reading in
            var marked = reading
            if index == 0 || accountIDs[index - 1] != reading.metric.accountID {
                marked.accountMarker = store.sessions.first { $0.id == reading.metric.accountID }?.account.color
            }
            return marked
        }
    }

    private func groupedReadings() -> [MetricReading] {
        var groups: [[(metric: MetricID, bucket: UsageBucket)]] = []
        for reading in pinnedReadings() {
            if let lastGroup = groups.last,
               let reference = lastGroup.first,
               reference.metric.accountID == reading.metric.accountID,
               resetTimeString(until: reference.bucket.resetAt) == resetTimeString(until: reading.bucket.resetAt) {
                groups[groups.count - 1].append(reading)
            } else {
                groups.append([reading])
            }
        }

        return groups.flatMap { group -> [MetricReading] in
            group.enumerated().map { index, reading in
                let isLastOfGroup = index == group.count - 1
                return MetricReading(
                    metric: reading.metric,
                    percent: reading.bucket.percent,
                    resetAt: reading.bucket.resetAt,
                    showsResetTime: isLastOfGroup && reading.bucket.resetAt != nil
                )
            }
        }
    }

    private func pinnedReadings() -> [(metric: MetricID, bucket: UsageBucket)] {
        store.sessions.flatMap { session -> [(metric: MetricID, bucket: UsageBucket)] in
            guard session.isConnected, case .loaded(let metrics) = session.state else { return [] }
            return metrics
                .map { (metric: MetricID(accountID: session.id, key: $0.key), bucket: $0.bucket) }
                .filter { settings.isPinned($0.metric) }
        }
    }

    private func color(for percentage: Double) -> Color {
        if percentage < 50 { return .green }
        else if percentage < 80 { return .yellow }
        else { return .red }
    }
}
