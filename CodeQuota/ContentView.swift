import SwiftUI

struct ContentView: View {
    @ObservedObject var store: AccountStore
    @State private var isRefreshing = false
    @State private var showSettings = false
    
    var body: some View {
        Group {
            if showSettings {
                SettingsView(store: store, onDismiss: { showSettings = false })
                    .frame(width: 400)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                mainView
                    .frame(width: 400)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .background(Color(nsColor: NSColor(white: 0.12, alpha: 1.0)))
        .environment(\.colorScheme, .dark)
        .onAppear {
            store.startAutoRefresh()
        }
    }
    
    // MARK: - Main View
    
    private var mainView: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header — uppercase tracked
            Text("CODEQUOTA")
                .font(.system(size: 11, weight: .semibold))
                .tracking(2.5)
                .foregroundColor(.secondary.opacity(0.5))
                .padding(.horizontal, 24)
                .padding(.top, 28)
                .padding(.bottom, 24)
            
            ForEach(store.sessions) { session in
                accountSection(session)
            }

            if store.sessions.isEmpty {
                notConnectedView
            }
            
            // Bottom actions — always visible
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 1)
                .padding(.horizontal, 24)
                .padding(.top, 4)
                .padding(.bottom, 12)
            
            HStack(spacing: 0) {
                Button(action: { showSettings = true }) {
                    Text("Settings")
                        .font(.system(size: 11))
                        .foregroundColor(Color(red: 0.49, green: 0.42, blue: 0.96))
                }
                .buttonStyle(PlainButtonStyle())
                
                Spacer()
                
                Button(action: { NSApplication.shared.terminate(nil) }) {
                    Text("Quit")
                        .font(.system(size: 11))
                        .foregroundColor(Color(red: 0.49, green: 0.42, blue: 0.96))
                }
                .buttonStyle(PlainButtonStyle())
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
    }
    
    // MARK: - Account Section

    private func accountSection(_ session: AccountSession) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // Section header — lighter weight from alt-3
            HStack {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(session.account.color)
                    .frame(width: 3, height: 12)

                Text(store.name(of: session))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary.opacity(0.6))

                if let detail = session.account.detail {
                    Text(detail)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary.opacity(0.3))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                
                Spacer()
                
                Text(session.lastUpdateText)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary.opacity(0.3))
                
                Button(action: { session.refresh() }) {
                    Image(systemName: "arrow.clockwise")
                        .foregroundColor(.secondary.opacity(0.3))
                        .font(.system(size: 10))
                }
                .buttonStyle(PlainButtonStyle())
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
            
            switch session.state {
            case .notConnected:
                inlineError("Disconnected. Reconnect this account in Settings.", actionTitle: "Settings") { showSettings = true }
                    .padding(.horizontal, 24).padding(.bottom, 16)
            case .loading:
                HStack { Spacer(); ProgressView().controlSize(.small); Spacer() }
                    .padding(.vertical, 12)
                    .padding(.horizontal, 24)
            case .loaded(let metrics):
                usageTiles(metrics)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 16)
                
            case .error(let msg):
                inlineError(msg) { session.refresh() }
                    .padding(.horizontal, 24).padding(.bottom, 16)
            }
            
            // Thin divider from alt-3
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 1)
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
        }
    }
    
    // MARK: - Usage Tiles

    private static let compactTilesPerRow = 2

    private func usageTiles(_ metrics: [UsageMetric]) -> some View {
        let main = metrics.first { $0.key == MetricKey.fiveHour }
        let compact = metrics.filter { $0.key != MetricKey.fiveHour }
        let rows = stride(from: 0, to: compact.count, by: Self.compactTilesPerRow).map {
            Array(compact[$0..<min($0 + Self.compactTilesPerRow, compact.count)])
        }

        return VStack(spacing: 8) {
            if let main = main {
                GradientTile(
                    icon: MetricKey.icon(of: main.key),
                    title: MetricKey.tileTitle(of: main.key),
                    percentage: main.bucket.percent,
                    detail: "Resets in: \(main.bucket.timeRemainingString)"
                )
            }

            ForEach(rows, id: \.first?.key) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.key) { metric in
                        GradientTile(
                            icon: MetricKey.icon(of: metric.key),
                            title: MetricKey.tileTitle(of: metric.key),
                            percentage: metric.bucket.percent,
                            detail: metric.bucket.timeRemainingString,
                            compact: true
                        )
                    }
                    if row.count < Self.compactTilesPerRow {
                        Color.clear
                    }
                }
            }
        }
    }

    // MARK: - Not Connected View
    
    private var notConnectedView: some View {
        VStack(spacing: 12) {
            Text("No accounts connected")
                .font(.system(size: 13))
                .foregroundColor(.secondary.opacity(0.5))
            
            Button(action: { showSettings = true }) {
                Text("Connect")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.accentColor)
            }
            .buttonStyle(PlainButtonStyle())
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
    }
    
    // MARK: - Inline Error
    
    private func inlineError(_ message: String, actionTitle: String = "Retry", action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Text(message)
                .font(.system(size: 11))
                .foregroundColor(.secondary.opacity(0.5))
                .lineLimit(2)
            Spacer()
            Button(actionTitle, action: action)
                .font(.system(size: 11))
                .foregroundColor(.accentColor)
                .buttonStyle(.borderless)
        }
    }
}

// MARK: - Gradient Tile

struct GradientTile: View {
    let icon: String
    let title: String
    let percentage: Double
    let detail: String
    var compact: Bool = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 10) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .foregroundColor(tileColor)
                    .font(.system(size: compact ? 12 : 14))
                
                if !compact {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                    
                    Spacer()
                }
                
                if compact {
                    Spacer()
                }
                
                // Large lightweight percentage from alt-3
                Text(String(format: "%.0f%%", percentage))
                    .font(.system(size: compact ? 18 : 22, weight: .light, design: .rounded))
                    .foregroundColor(tileColor)
            }
            
            if compact {
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.primary.opacity(0.7))
            }
            
            // Thin progress bar (3px from alt-3)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Color.primary.opacity(0.06))
                        .frame(height: 3)
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(tileColor)
                        .frame(width: max(0, geo.size.width * CGFloat(min(percentage, 100) / 100)), height: 3)
                }
            }
            .frame(height: 3)
            
            Text(detail)
                .font(.system(size: compact ? 9 : 10))
                .foregroundColor(.secondary.opacity(0.35))
                .lineLimit(1)
        }
        .padding(compact ? 12 : 14)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(
                    LinearGradient(
                        gradient: Gradient(colors: [
                            tileColor.opacity(0.08),
                            tileColor.opacity(0.02)
                        ]),
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(tileColor.opacity(0.12), lineWidth: 0.5)
        )
    }
    
    private var tileColor: Color {
        if percentage < 50 { return .green }
        else if percentage < 80 { return .yellow }
        else { return .red }
    }
}

// MARK: - Progress Bar (kept for compatibility)

struct ProgressBar: View {
    let percentage: Double
    
    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4)
                    .fill(.primary.opacity(0.1))
                    .frame(height: 6)
                RoundedRectangle(cornerRadius: 4)
                    .fill(color(for: percentage))
                    .frame(width: max(0, geometry.size.width * CGFloat(percentage / 100)), height: 6)
            }
        }
        .frame(height: 6)
    }
    
    private func color(for percentage: Double) -> Color {
        if percentage < 50 { return .green }
        else if percentage < 80 { return .yellow }
        else { return .red }
    }
}
