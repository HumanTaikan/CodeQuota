import Foundation
import Combine

enum SignInDecision: Equatable {
    case add
    case reconnect(UUID)
    case reject
}

class AccountStore: ObservableObject {
    static let accountsKey = "accounts"
    static let defaultClaudeLabel = "Claude"
    static let duplicateAccountMessage = "This Claude account is already connected. "
        + "To add another one, switch accounts on claude.ai, then sign in again."

    @Published private(set) var sessions: [AccountSession] = []

    let claudeSignIn = AnthropicOAuthFlow()

    private let defaults: UserDefaults
    private let menuBarSettings: MenuBarSettings
    private var changeForwarders: [UUID: AnyCancellable] = [:]
    private var signInForwarder: AnyCancellable?

    init(defaults: UserDefaults, menuBarSettings: MenuBarSettings) {
        self.defaults = defaults
        self.menuBarSettings = menuBarSettings
        for account in Self.withColors(Self.loadAccounts(from: defaults)) {
            attach(account)
        }
        saveAccounts()
        removeDuplicates()
        signInForwarder = claudeSignIn.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        claudeSignIn.onSignedIn = { [weak self] credentials, completion in
            self?.claudeSignedIn(with: credentials, completion: completion)
        }
    }

    // MARK: - Persistence

    static func loadAccounts(from defaults: UserDefaults) -> [Account] {
        guard let data = defaults.data(forKey: accountsKey) else { return [] }
        return (try? JSONDecoder().decode([Account].self, from: data)) ?? []
    }

    static func saveAccounts(_ accounts: [Account], to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(accounts) else { return }
        defaults.set(data, forKey: accountsKey)
    }

    private func saveAccounts() {
        Self.saveAccounts(sessions.map(\.account), to: defaults)
    }

    // MARK: - Colors and duplicates

    static func withColors(_ accounts: [Account]) -> [Account] {
        var colored: [Account] = []
        for var account in accounts {
            if account.colorIndex == nil {
                account.colorIndex = AccountPalette.firstFreeIndex(among: colored + accounts)
            }
            colored.append(account)
        }
        return colored
    }

    // The same login can slip in twice when it is added before an older account's profile is known:
    // keep the oldest, drop the later copies.
    static func duplicateIDs(in accounts: [Account]) -> [UUID] {
        var seenIdentities: Set<String> = []
        return accounts.compactMap { account in
            guard let identity = account.identity else { return nil }
            return seenIdentities.insert(identity).inserted ? nil : account.id
        }
    }

    private func removeDuplicates() {
        let duplicates = Set(Self.duplicateIDs(in: sessions.map(\.account)))
        sessions.filter { duplicates.contains($0.id) }.forEach(remove)
    }

    // MARK: - Names

    static func displayNames(of accounts: [Account]) -> [UUID: String] {
        var countsByAutoLabel: [String: Int] = [:]
        var names: [UUID: String] = [:]
        for account in accounts {
            if let customLabel = account.customLabel {
                names[account.id] = customLabel
                continue
            }
            let rank = (countsByAutoLabel[account.autoLabel] ?? 0) + 1
            countsByAutoLabel[account.autoLabel] = rank
            names[account.id] = rank == 1 ? account.autoLabel : "\(account.autoLabel) \(rank)"
        }
        return names
    }

    func name(of session: AccountSession) -> String {
        Self.displayNames(of: sessions.map(\.account))[session.id] ?? session.account.label
    }

    func rename(_ session: AccountSession, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        session.rename(to: trimmed.isEmpty ? nil : trimmed)
    }

    // MARK: - Sign-In

    static func signInDecision(identity: String?, accounts: [Account], connectedIDs: Set<UUID>) -> SignInDecision {
        guard let identity = identity,
              let match = accounts.first(where: { $0.identity == identity }) else { return .add }
        return connectedIDs.contains(match.id) ? .reject : .reconnect(match.id)
    }

    func claudeSignedIn(with credentials: OAuthCredentials, completion: @escaping (SignInOutcome) -> Void) {
        AnthropicProfile.fetch(accessToken: credentials.accessToken) { [weak self] profile in
            guard let self = self else { return }
            completion(self.connectClaudeAccount(credentials: credentials, profile: profile))
        }
    }

    private func connectClaudeAccount(credentials: OAuthCredentials, profile: AnthropicProfile?) -> SignInOutcome {
        let decision = Self.signInDecision(
            identity: profile?.identity,
            accounts: sessions.map(\.account),
            connectedIDs: Set(sessions.filter(\.isConnected).map(\.id))
        )

        let session: AccountSession
        switch decision {
        case .reject:
            return .rejected(Self.duplicateAccountMessage)
        case .reconnect(let id):
            guard let existing = sessions.first(where: { $0.id == id }) else { return .rejected("Account not found.") }
            session = existing
        case .add:
            let colorIndex = AccountPalette.firstFreeIndex(among: sessions.map(\.account))
            session = attach(Account(provider: .claude, autoLabel: Self.defaultClaudeLabel, colorIndex: colorIndex))
            menuBarSettings.pin(MetricID(accountID: session.id, key: MetricKey.fiveHour))
        }

        if let profile = profile {
            session.apply(profile)
        }
        saveAccounts()
        session.connect(with: credentials)
        if decision == .add {
            session.startAutoRefresh()
        } else {
            session.refresh()
        }
        let accountName = [name(of: session), session.account.detail].compactMap { $0 }.joined(separator: " · ")
        return .connected(accountName: accountName)
    }

    // MARK: - Accounts

    func startAutoRefresh() {
        sessions.forEach { $0.startAutoRefresh() }
    }

    func remove(_ session: AccountSession) {
        session.forget()
        changeForwarders[session.id] = nil
        sessions.removeAll { $0.id == session.id }
        saveAccounts()
        menuBarSettings.unpinAll(of: session.id)
    }

    @discardableResult
    private func attach(_ account: Account) -> AccountSession {
        let session = AccountSession(account: account, defaults: defaults)
        changeForwarders[account.id] = session.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        session.onAccountChange = { [weak self] in
            self?.saveAccounts()
            DispatchQueue.main.async { self?.removeDuplicates() }
        }
        sessions.append(session)
        return session
    }
}
