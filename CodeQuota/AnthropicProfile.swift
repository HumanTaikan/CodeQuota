import Foundation

struct AnthropicProfile: Equatable {
    private static let profileURL = URL(string: "https://api.anthropic.com/api/oauth/profile")!
    private static let planNamesByOrganizationType = [
        "claude_max": "Max",
        "claude_pro": "Pro",
        "claude_team": "Team",
        "claude_enterprise": "Enterprise",
    ]

    let identity: String
    let email: String?
    let organizationName: String?
    let planName: String?

    var autoLabel: String {
        planName.map { "\(AccountStore.defaultClaudeLabel) \($0)" } ?? AccountStore.defaultClaudeLabel
    }

    var detail: String? {
        email ?? organizationName
    }

    init(identity: String, email: String?, organizationName: String?, planName: String?) {
        self.identity = identity
        self.email = email
        self.organizationName = organizationName
        self.planName = planName
    }

    // One Claude login can belong to several organizations, each with its own quota:
    // the identity is the account and the organization together.
    init?(json: [String: Any]) {
        guard let account = json["account"] as? [String: Any],
              let accountID = account["uuid"] as? String else { return nil }
        let organization = json["organization"] as? [String: Any]
        let organizationID = organization?["uuid"] as? String ?? ""

        self.init(
            identity: "\(accountID)/\(organizationID)",
            email: account["email"] as? String ?? account["email_address"] as? String,
            organizationName: organization?["name"] as? String,
            planName: Self.planName(account: account, organization: organization)
        )
    }

    private static func planName(account: [String: Any], organization: [String: Any]?) -> String? {
        if let type = organization?["organization_type"] as? String, let name = planNamesByOrganizationType[type] {
            return name
        }
        if account["has_claude_max"] as? Bool == true { return "Max" }
        if account["has_claude_pro"] as? Bool == true { return "Pro" }
        return nil
    }

    static func fetch(accessToken: String, completion: @escaping (AnthropicProfile?) -> Void) {
        var request = URLRequest(url: profileURL)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        URLSession.shared.dataTask(with: request) { data, response, error in
            let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let profile = json.flatMap { AnthropicProfile(json: $0) }
            if profile == nil {
                let body = data.flatMap { String(data: $0, encoding: .utf8) } ?? "(nil)"
                print("[Profile] HTTP \(statusCode) error=\(String(describing: error)) body=\(body.prefix(300))")
            }
            DispatchQueue.main.async { completion(profile) }
        }.resume()
    }
}
