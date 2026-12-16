import XCTest
@testable import CodeQuota

final class AnthropicProfileTests: XCTestCase {

    private func profileJSON(account: [String: Any] = ["uuid": "acc-1", "email": "me@example.com"],
                             organization: [String: Any]? = ["uuid": "org-1", "name": "Acme", "organization_type": "claude_max"]) -> [String: Any] {
        var json: [String: Any] = ["account": account]
        if let organization = organization {
            json["organization"] = organization
        }
        return json
    }

    func testParse_readsIdentityEmailOrganizationAndPlan() {
        let profile = AnthropicProfile(json: profileJSON())
        XCTAssertEqual(profile, AnthropicProfile(identity: "acc-1/org-1", email: "me@example.com",
                                                 organizationName: "Acme", planName: "Max"))
    }

    func testParse_sameLoginInTwoOrganizations_hasTwoIdentities() {
        let personal = AnthropicProfile(json: profileJSON(organization: ["uuid": "org-1"]))
        let team = AnthropicProfile(json: profileJSON(organization: ["uuid": "org-2"]))
        XCTAssertNotEqual(personal?.identity, team?.identity)
    }

    func testParse_withoutAccountUUID_returnsNil() {
        XCTAssertNil(AnthropicProfile(json: profileJSON(account: ["email": "me@example.com"])))
    }

    func testParse_unknownOrganizationType_fallsBackOnAccountFlags() {
        let profile = AnthropicProfile(json: profileJSON(
            account: ["uuid": "acc-1", "has_claude_pro": true],
            organization: ["uuid": "org-1", "organization_type": "something_new"]
        ))
        XCTAssertEqual(profile?.planName, "Pro")
    }

    func testParse_noPlanInformation_hasNoPlanName() {
        let profile = AnthropicProfile(json: profileJSON(organization: nil))
        XCTAssertNil(profile?.planName)
        XCTAssertEqual(profile?.identity, "acc-1/")
    }

    func testAutoLabel_includesThePlan() {
        XCTAssertEqual(AnthropicProfile(json: profileJSON())?.autoLabel, "Claude Max")
        XCTAssertEqual(AnthropicProfile(json: profileJSON(organization: nil))?.autoLabel, "Claude")
    }

    func testDetail_prefersEmailOverOrganization() {
        XCTAssertEqual(AnthropicProfile(json: profileJSON())?.detail, "me@example.com")
        XCTAssertEqual(AnthropicProfile(json: profileJSON(account: ["uuid": "acc-1"]))?.detail, "Acme")
    }

    func testAccountApply_copiesTheProfileButKeepsTheCustomLabel() throws {
        var account = Account(provider: .claude, autoLabel: "Claude", customLabel: "Work")
        account.apply(try XCTUnwrap(AnthropicProfile(json: profileJSON())))
        XCTAssertEqual(account.autoLabel, "Claude Max")
        XCTAssertEqual(account.detail, "me@example.com")
        XCTAssertEqual(account.identity, "acc-1/org-1")
        XCTAssertEqual(account.label, "Work")
    }

    func testAccount_decodesTheFirstMultiAccountFormat() throws {
        let id = UUID()
        let stored = #"[{"id":"\#(id.uuidString)","provider":"claude","label":"Claude"}]"#
        let accounts = try JSONDecoder().decode([Account].self, from: Data(stored.utf8))
        XCTAssertEqual(accounts, [Account(id: id, provider: .claude, autoLabel: "Claude")])
    }

    // MARK: - Callback page

    func testResultPage_escapesTheAccountName() {
        let html = OAuthResultPage.connected(accountName: "<b>Claude</b> & co").html
        XCTAssertTrue(html.contains("&lt;b&gt;Claude&lt;/b&gt; &amp; co"))
        XCTAssertFalse(html.contains("<b>Claude"))
    }

    func testResultPage_failureUsesTheFailureBadge() {
        let page = OAuthResultPage.failed(AccountStore.duplicateAccountMessage)
        XCTAssertFalse(page.succeeded)
        XCTAssertTrue(page.html.contains("badge fail"))
        XCTAssertTrue(page.html.contains("already connected"))
    }
}
