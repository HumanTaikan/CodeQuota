import XCTest
@testable import CodeQuota

final class AccountStoreTests: XCTestCase {

    private var testDefaults: UserDefaults!
    private let account = Account(provider: .claude, autoLabel: "Claude")
    private let otherAccount = Account(provider: .claude, autoLabel: "Claude Max")

    override func setUp() {
        super.setUp()
        testDefaults = UserDefaults(suiteName: "com.codequota.tests.\(name)")!
        testDefaults.removePersistentDomain(forName: "com.codequota.tests.\(name)")
    }

    override func tearDown() {
        testDefaults.removePersistentDomain(forName: "com.codequota.tests.\(name)")
        testDefaults = nil
        super.tearDown()
    }

    private func storeCredentials(for account: Account) throws {
        let creds = OAuthCredentials(accessToken: "a", refreshToken: "r", expiresAt: Date().addingTimeInterval(3600))
        testDefaults.set(try JSONEncoder().encode(creds), forKey: AccountSession.credentialsKey(for: account.id))
    }

    func testLoadAccounts_nothingStored_returnsEmpty() {
        XCTAssertTrue(AccountStore.loadAccounts(from: testDefaults).isEmpty)
    }

    func testSaveAccounts_roundTripsInOrder() {
        AccountStore.saveAccounts([account, otherAccount], to: testDefaults)
        XCTAssertEqual(AccountStore.loadAccounts(from: testDefaults), [account, otherAccount])
    }

    func testInit_opensOneSessionPerStoredAccount() throws {
        AccountStore.saveAccounts([account, otherAccount], to: testDefaults)
        try storeCredentials(for: account)

        let store = AccountStore(defaults: testDefaults, menuBarSettings: MenuBarSettings(defaults: testDefaults))

        XCTAssertEqual(store.sessions.map(\.id), [account.id, otherAccount.id])
        XCTAssertEqual(store.sessions.map(\.isConnected), [true, false])
    }

    func testRemove_erasesTheAccountItsStorageAndItsPins() throws {
        AccountStore.saveAccounts([account, otherAccount], to: testDefaults)
        try storeCredentials(for: account)
        testDefaults.set(Data("[]".utf8), forKey: AccountSession.cachedUsageKey(for: account.id))
        let settings = MenuBarSettings(defaults: testDefaults)
        let otherPin = MetricID(accountID: otherAccount.id, key: MetricKey.fiveHour)
        settings.pinnedMetrics = [MetricID(accountID: account.id, key: MetricKey.fiveHour), otherPin]
        let store = AccountStore(defaults: testDefaults, menuBarSettings: settings)

        store.remove(try XCTUnwrap(store.sessions.first))

        XCTAssertEqual(store.sessions.map(\.id), [otherAccount.id])
        XCTAssertEqual(AccountStore.loadAccounts(from: testDefaults).map(\.id), [otherAccount.id])
        XCTAssertNil(testDefaults.object(forKey: AccountSession.credentialsKey(for: account.id)))
        XCTAssertNil(testDefaults.object(forKey: AccountSession.cachedUsageKey(for: account.id)))
        XCTAssertEqual(settings.pinnedMetrics, [otherPin])
    }

    // MARK: - Names

    func testDisplayNames_sameAutoLabel_getsAnOrderSuffix() {
        let first = Account(provider: .claude, autoLabel: "Claude Max")
        let second = Account(provider: .claude, autoLabel: "Claude Max")
        let pro = Account(provider: .claude, autoLabel: "Claude Pro")

        let names = AccountStore.displayNames(of: [first, pro, second])

        XCTAssertEqual(names[first.id], "Claude Max")
        XCTAssertEqual(names[second.id], "Claude Max 2")
        XCTAssertEqual(names[pro.id], "Claude Pro")
    }

    func testDisplayNames_customLabelWins_andLeavesTheOrderToOthers() {
        let renamed = Account(provider: .claude, autoLabel: "Claude Max", customLabel: "Work")
        let other = Account(provider: .claude, autoLabel: "Claude Max")

        let names = AccountStore.displayNames(of: [renamed, other])

        XCTAssertEqual(names[renamed.id], "Work")
        XCTAssertEqual(names[other.id], "Claude Max")
    }

    func testRename_trimsSavesAndEmptyRevertsToAutoLabel() throws {
        AccountStore.saveAccounts([account], to: testDefaults)
        let store = AccountStore(defaults: testDefaults, menuBarSettings: MenuBarSettings(defaults: testDefaults))
        let session = try XCTUnwrap(store.sessions.first)

        store.rename(session, to: "  Perso  ")
        XCTAssertEqual(store.name(of: session), "Perso")
        XCTAssertEqual(AccountStore.loadAccounts(from: testDefaults).first?.customLabel, "Perso")

        store.rename(session, to: "   ")
        XCTAssertNil(session.account.customLabel)
        XCTAssertEqual(store.name(of: session), account.autoLabel)
    }

    // MARK: - Sign-in decision

    func testSignInDecision_unknownIdentity_adds() {
        let known = Account(provider: .claude, autoLabel: "Claude Max", identity: "acc-1/org-1")
        XCTAssertEqual(AccountStore.signInDecision(identity: "acc-2/org-1", accounts: [known], connectedIDs: [known.id]), .add)
    }

    func testSignInDecision_noProfile_adds() {
        let known = Account(provider: .claude, autoLabel: "Claude Max", identity: "acc-1/org-1")
        XCTAssertEqual(AccountStore.signInDecision(identity: nil, accounts: [known], connectedIDs: [known.id]), .add)
    }

    func testSignInDecision_connectedSameIdentity_rejects() {
        let known = Account(provider: .claude, autoLabel: "Claude Max", identity: "acc-1/org-1")
        XCTAssertEqual(AccountStore.signInDecision(identity: "acc-1/org-1", accounts: [known], connectedIDs: [known.id]), .reject)
    }

    func testSignInDecision_disconnectedSameIdentity_reconnects() {
        let known = Account(provider: .claude, autoLabel: "Claude Max", identity: "acc-1/org-1")
        XCTAssertEqual(AccountStore.signInDecision(identity: "acc-1/org-1", accounts: [known], connectedIDs: []), .reconnect(known.id))
    }

    // MARK: - Colors

    func testWithColors_keepsExistingColorsAndFillsTheGaps() {
        let blue = Account(provider: .claude, autoLabel: "A", colorIndex: 1)
        let first = Account(provider: .claude, autoLabel: "B")
        let second = Account(provider: .claude, autoLabel: "C")

        let colored = AccountStore.withColors([blue, first, second])

        XCTAssertEqual(colored.map(\.colorIndex), [1, 0, 2])
    }

    func testFirstFreeIndex_reusesARemovedAccountsColor() {
        let accounts = [
            Account(provider: .claude, autoLabel: "A", colorIndex: 0),
            Account(provider: .claude, autoLabel: "B", colorIndex: 2),
        ]
        XCTAssertEqual(AccountPalette.firstFreeIndex(among: accounts), 1)
    }

    func testInit_givesStoredAccountsAColorAndSavesIt() {
        AccountStore.saveAccounts([account], to: testDefaults)

        _ = AccountStore(defaults: testDefaults, menuBarSettings: MenuBarSettings(defaults: testDefaults))

        XCTAssertEqual(AccountStore.loadAccounts(from: testDefaults).first?.colorIndex, 0)
    }

    // MARK: - Duplicates

    func testDuplicateIDs_flagsLaterCopiesOfAnIdentity() {
        let oldest = Account(provider: .claude, autoLabel: "Claude Team", identity: "acc-1/org-1")
        let unknown = Account(provider: .claude, autoLabel: "Claude")
        let copy = Account(provider: .claude, autoLabel: "Claude Team", identity: "acc-1/org-1")
        let other = Account(provider: .claude, autoLabel: "Claude Pro", identity: "acc-2/org-2")

        XCTAssertEqual(AccountStore.duplicateIDs(in: [oldest, unknown, copy, other]), [copy.id])
    }

    func testInit_removesDuplicateAccountsAndTheirPins() throws {
        let oldest = Account(provider: .claude, autoLabel: "Claude Team", identity: "acc-1/org-1")
        let copy = Account(provider: .claude, autoLabel: "Claude Team", identity: "acc-1/org-1")
        AccountStore.saveAccounts([oldest, copy], to: testDefaults)
        try storeCredentials(for: copy)
        let settings = MenuBarSettings(defaults: testDefaults)
        settings.pinnedMetrics = [MetricID(accountID: copy.id, key: MetricKey.fiveHour)]

        let store = AccountStore(defaults: testDefaults, menuBarSettings: settings)

        XCTAssertEqual(store.sessions.map(\.id), [oldest.id])
        XCTAssertEqual(AccountStore.loadAccounts(from: testDefaults).map(\.id), [oldest.id])
        XCTAssertNil(testDefaults.object(forKey: AccountSession.credentialsKey(for: copy.id)))
        XCTAssertTrue(settings.pinnedMetrics.isEmpty)
    }
}
