import SwiftUI
import AppKit

// Brand violet from the logo
private let violet = Color(red: 0.49, green: 0.42, blue: 0.96)

struct SettingsView: View {
    @ObservedObject var store: AccountStore
    @ObservedObject var menuBarSettings = MenuBarSettings.shared
    @ObservedObject var updater = UpdaterViewModel.shared!
    @State private var anthropicCode: String = ""
    @State private var anthropicURL: URL?
    @State private var renamingID: UUID?
    @State private var draftName: String = ""
    
    var onDismiss: () -> Void

    private var anthropicAuth: AnthropicOAuthFlow { store.claudeSignIn }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack {
                Button(action: onDismiss) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11))
                        Text("Back")
                            .font(.system(size: 11))
                    }
                    .foregroundColor(violet)
                }
                .buttonStyle(PlainButtonStyle())
                
                Spacer()
                
                Text("SETTINGS")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(2.5)
                    .foregroundColor(.secondary.opacity(0.5))
                
                Spacer()
                
                // Balance spacer
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left").font(.system(size: 11))
                    Text("Back").font(.system(size: 11))
                }
                .opacity(0)
            }
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .padding(.bottom, 20)
            
            // --- Accounts ---
            accountsSection
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            
            // Thin divider
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 1)
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            
            // --- Menu Bar ---
            metricSection
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            
            // Thin divider
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 1)
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            
            // --- Updates ---
            updatesSection
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
        }
    }
    
    // MARK: - Accounts
    
    private var accountsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("ACCOUNTS")
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.5)
                .foregroundColor(.secondary.opacity(0.3))
                .padding(.bottom, 2)

            ForEach(store.sessions) { session in
                accountRow(session)
            }

            if anthropicAuth.isActive {
                anthropicAuthFlow
                    .padding(.leading, 20)
                    .padding(.vertical, 4)
            } else {
                Button(action: startClaudeSignIn) {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 9, weight: .semibold))
                        Text("Add Claude account")
                            .font(.system(size: 11))
                    }
                    .foregroundColor(violet)
                }
                .buttonStyle(PlainButtonStyle())
                .padding(.top, 2)
            }
        }
    }
    
    // MARK: - Account Row
    
    private func accountRow(_ session: AccountSession) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(session.isConnected ? session.account.color : Color.primary.opacity(0.15))
                .frame(width: 7, height: 7)

            if renamingID == session.id {
                TextField(session.account.autoLabel, text: $draftName)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11))
                    .onSubmit { commitRename(of: session) }

                Button("Save") { commitRename(of: session) }
                    .font(.system(size: 11))
                    .foregroundColor(violet)
                    .buttonStyle(PlainButtonStyle())

                Button("Cancel") { renamingID = nil }
                    .font(.system(size: 10))
                    .foregroundColor(.secondary.opacity(0.4))
                    .buttonStyle(PlainButtonStyle())
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.name(of: session))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(session.isConnected ? .primary.opacity(0.7) : .secondary.opacity(0.4))
                    if let detail = session.account.detail {
                        Text(detail)
                            .font(.system(size: 9))
                            .foregroundColor(.secondary.opacity(0.35))
                            .lineLimit(1)
                    }
                }

                Spacer()

                if !session.isConnected && !anthropicAuth.isActive {
                    Button("Reconnect", action: startClaudeSignIn)
                        .font(.system(size: 11))
                        .foregroundColor(violet)
                        .buttonStyle(PlainButtonStyle())
                }

                circleIconButton("pencil") {
                    draftName = session.account.customLabel ?? ""
                    renamingID = session.id
                }

                circleIconButton("xmark") {
                    store.remove(session)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func circleIconButton(_ systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 8, weight: .semibold))
                .foregroundColor(.secondary.opacity(0.3))
                .frame(width: 18, height: 18)
                .background(Color.primary.opacity(0.06))
                .clipShape(Circle())
        }
        .buttonStyle(PlainButtonStyle())
    }

    private func commitRename(of session: AccountSession) {
        store.rename(session, to: draftName)
        renamingID = nil
    }

    private func startClaudeSignIn() {
        anthropicURL = nil
        anthropicCode = ""
        anthropicAuth.startBrowserSignIn { url in _ = NSWorkspace.shared.open(url) }
    }
    
    // MARK: - Anthropic Auth Flow (inline)
    
    private var anthropicAuthFlow: some View {
        VStack(alignment: .leading, spacing: 10) {
            if anthropicURL == nil {
                browserSignInStatus
            } else {
                manualSignInSteps
            }

            Text("Needs a paid Claude plan (Pro, Max, Team or Enterprise).")
                .font(.system(size: 10))
                .foregroundColor(.secondary.opacity(0.35))

            if let error = anthropicAuth.authError {
                Text(error)
                    .font(.system(size: 10))
                    .foregroundColor(.red.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button("Cancel") {
                anthropicAuth.resetSignIn()
                anthropicURL = nil
                anthropicCode = ""
            }
            .font(.system(size: 10))
            .foregroundColor(.secondary.opacity(0.3))
            .buttonStyle(PlainButtonStyle())
        }
    }

    private var browserSignInStatus: some View {
        VStack(alignment: .leading, spacing: 8) {
            if anthropicAuth.isWaitingForBrowser || anthropicAuth.isExchangingCode {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(anthropicAuth.isExchangingCode ? "Signing in..." : "Finish signing in in your browser")
                        .font(.system(size: 11))
                        .foregroundColor(.primary.opacity(0.6))
                }
            }

            Button(action: { anthropicURL = anthropicAuth.generateManualAuthorizationURL() }) {
                Text("Paste a code instead")
                    .font(.system(size: 10))
                    .foregroundColor(violet)
            }
            .buttonStyle(PlainButtonStyle())
        }
    }

    private var manualSignInSteps: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Step 1
            HStack(spacing: 6) {
                Text("1")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundColor(.secondary.opacity(0.4))
                Text("Open authorization page")
                    .font(.system(size: 11))
                    .foregroundColor(.primary.opacity(0.6))
            }
            
            if let url = anthropicURL {
                Button(action: { NSWorkspace.shared.open(url) }) {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 10))
                        Text("Open in Browser")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundColor(violet)
                }
                .buttonStyle(PlainButtonStyle())
            }
            
            // Step 2
            HStack(spacing: 6) {
                Text("2")
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundColor(.secondary.opacity(0.4))
                Text("Paste authorization code")
                    .font(.system(size: 11))
                    .foregroundColor(.primary.opacity(0.6))
            }
            
            HStack(spacing: 8) {
                TextField("Paste code...", text: $anthropicCode)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    .disabled(anthropicAuth.isExchangingCode)
                
                Button(action: {
                    guard !anthropicCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                    anthropicAuth.exchangeCode(anthropicCode)
                }) {
                    if anthropicAuth.isExchangingCode {
                        ProgressView().controlSize(.small).frame(width: 50)
                    } else {
                        Text("Submit")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(violet)
                            .frame(width: 50)
                    }
                }
                .buttonStyle(PlainButtonStyle())
                .disabled(anthropicCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || anthropicAuth.isExchangingCode)
            }
        }
    }
    
    // MARK: - Metric Section
    
    private var metricSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("MENU BAR")
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.5)
                .foregroundColor(.secondary.opacity(0.3))
                .padding(.bottom, 2)
            
            ForEach(availableMetrics, id: \.metric) { option in
                let isPinned = menuBarSettings.isPinned(option.metric)

                Button(action: { menuBarSettings.togglePin(option.metric) }) {
                    HStack(spacing: 8) {
                        Image(systemName: isPinned ? "eye" : "eye.slash")
                            .font(.system(size: 9))
                            .foregroundColor(isPinned ? violet : .secondary.opacity(0.2))
                            .frame(width: 16)

                        Text(option.displayName)
                            .font(.system(size: 11, weight: isPinned ? .medium : .regular))
                            .foregroundColor(isPinned ? .primary.opacity(0.8) : .secondary.opacity(0.4))

                        Spacer()
                    }
                }
                .buttonStyle(PlainButtonStyle())
                .padding(.vertical, 2)
            }
            
            // Show reset time toggle
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 1)
                .padding(.vertical, 8)
            
            Toggle(isOn: $menuBarSettings.showResetTime) {
                Text("Show reset time")
                    .font(.system(size: 11))
                    .foregroundColor(.primary.opacity(0.7))
            }
            .toggleStyle(SwitchToggleStyle(tint: violet))
            .controlSize(.mini)
        }
    }
    
    // MARK: - Updates Section
    
    private var updatesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("UPDATES")
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.5)
                .foregroundColor(.secondary.opacity(0.3))
                .padding(.bottom, 2)
            
            Toggle(isOn: $updater.automaticallyChecksForUpdates) {
                Text("Check automatically")
                    .font(.system(size: 11))
                    .foregroundColor(.primary.opacity(0.7))
            }
            .toggleStyle(SwitchToggleStyle(tint: violet))
            .controlSize(.mini)
            
            HStack {
                Text("Version \(updater.appVersion)")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary.opacity(0.3))
                
                Spacer()
                
                Button(action: { updater.checkForUpdates() }) {
                    Text("Check for Updates")
                        .font(.system(size: 11))
                        .foregroundColor(violet)
                }
                .buttonStyle(PlainButtonStyle())
                .disabled(!updater.canCheckForUpdates)
                .opacity(updater.canCheckForUpdates ? 1.0 : 0.4)
            }
            .padding(.top, 2)
        }
    }
    
    // MARK: - Helpers
    
    private struct MetricOption {
        let metric: MetricID
        let displayName: String
    }

    private var availableMetrics: [MetricOption] {
        store.sessions.filter(\.isConnected).flatMap { session -> [MetricOption] in
            guard case .loaded(let metrics) = session.state else { return [] }
            return metrics.map {
                MetricOption(
                    metric: MetricID(accountID: session.id, key: $0.key),
                    displayName: "\(store.name(of: session)) \u{2014} \(MetricKey.title(of: $0.key))"
                )
            }
        }
    }
    
    private var errorDot: some View {
        Circle()
            .fill(Color.red.opacity(0.7))
            .frame(width: 5, height: 5)
    }
}
