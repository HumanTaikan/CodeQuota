import Foundation

// MARK: - Auth Credentials

struct OAuthCredentials: Codable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    
    var isExpired: Bool {
        Date() >= expiresAt
    }
}

extension OAuthCredentials {
    private static let defaultLifetime: TimeInterval = 3600

    init?(tokenResponse json: [String: Any], fallbackRefreshToken: String? = nil, now: Date = Date()) {
        guard let accessToken = json["access_token"] as? String,
              let refreshToken = (json["refresh_token"] as? String) ?? fallbackRefreshToken else { return nil }
        let expiresIn = (json["expires_in"] as? NSNumber)?.doubleValue ?? Self.defaultLifetime
        self.init(accessToken: accessToken, refreshToken: refreshToken, expiresAt: now.addingTimeInterval(expiresIn))
    }
}

// MARK: - OAuth Flow

enum SignInOutcome: Equatable {
    case connected(accountName: String)
    case rejected(String)
}

class AnthropicOAuthFlow: ObservableObject {
    typealias SignInHandler = (OAuthCredentials, @escaping (SignInOutcome) -> Void) -> Void

    private struct SignInFailure: Error {
        let message: String
    }

    private static let clientID = "9d1c250a-e61b-44d9-88ed-5944d1962f5e"
    private static let authorizeURL = "https://claude.com/cai/oauth/authorize"
    private static let manualRedirectURI = "https://platform.claude.com/oauth/code/callback"
    private static let scopes = "org:create_api_key user:profile user:inference"
    private static let tokenURL = URL(string: "https://platform.claude.com/v1/oauth/token")!

    static let userAgent: String = {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        return "CodeQuota/\(version)"
    }()
    
    @Published private(set) var isActive: Bool = false
    @Published var isExchangingCode: Bool = false
    @Published private(set) var isWaitingForBrowser: Bool = false
    @Published var authError: String?
    
    private var currentVerifier: String?
    private var pendingRedirectURI: String?
    private var loopbackServer: OAuthLoopbackServer?

    var onSignedIn: SignInHandler?

    // MARK: - Authorization URL

    func generateManualAuthorizationURL() -> URL {
        stopLoopbackServer()
        isActive = true
        return generateAuthorizationURL(redirectURI: Self.manualRedirectURI, state: Self.generateState())
    }

    private static func generateState() -> String {
        PKCEHelper.base64URLEncode(PKCEHelper.generateRandomBytes(32))
    }

    private func generateAuthorizationURL(redirectURI: String, state: String) -> URL {
        let pkce = PKCEHelper.generatePKCE()
        currentVerifier = pkce.verifier
        pendingRedirectURI = redirectURI

        var components = URLComponents(string: Self.authorizeURL)!
        components.queryItems = [
            URLQueryItem(name: "code", value: "true"),
            URLQueryItem(name: "client_id", value: Self.clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "scope", value: Self.scopes),
            URLQueryItem(name: "code_challenge", value: pkce.challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
        ]

        return components.url!
    }

    // MARK: - Browser Sign-In

    func startBrowserSignIn(openURL: @escaping (URL) -> Void) {
        stopLoopbackServer()
        authError = nil
        isActive = true

        let state = Self.generateState()
        let server: OAuthLoopbackServer
        do {
            server = try OAuthLoopbackServer(expectedState: state)
        } catch {
            authError = "Automatic sign-in unavailable: \(error.localizedDescription). Paste a code instead."
            return
        }

        loopbackServer = server
        isWaitingForBrowser = true
        server.start(
            onReady: { [weak self] port in
                guard let self = self else { return }
                openURL(self.generateAuthorizationURL(redirectURI: "http://localhost:\(port)/callback", state: state))
            },
            onFailure: { [weak self] error in
                self?.stopLoopbackServer()
                self?.authError = "Automatic sign-in unavailable: \(error.localizedDescription). Paste a code instead."
            },
            onCallback: { [weak self] callback, respond in
                guard let self = self else {
                    respond(.failed("CodeQuota is no longer waiting for this sign-in."))
                    return
                }
                self.handleBrowserCallback(callback, respond: respond)
            }
        )
    }

    private func handleBrowserCallback(_ callback: Result<OAuthCallback, OAuthCallback.ParseError>,
                                       respond: @escaping OAuthLoopbackServer.Respond) {
        stopLoopbackServer()
        switch callback {
        case .success(let received):
            exchange(code: received.code, state: received.state, respond: respond)
        case .failure(.authorizationDenied(let reason)):
            fail("Auth error: \(reason)", respond: respond)
        case .failure(.ignored):
            fail("Unexpected sign-in request.", respond: respond)
        }
    }

    private func stopLoopbackServer() {
        loopbackServer?.stop()
        loopbackServer = nil
        isWaitingForBrowser = false
    }

    private static func makeTokenRequest(body: [String: Any]) -> URLRequest {
        var request = URLRequest(url: Self.tokenURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }

    // MARK: - Code Exchange
    
    /// Exchange the authorization code for access + refresh tokens.
    func exchangeCode(_ rawCode: String) {
        // The code may contain "#state" appended
        let splits = rawCode.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "#")
        exchange(code: splits[0], state: splits.count > 1 ? splits[1] : nil)
    }

    private func exchange(code: String, state: String?, respond: @escaping OAuthLoopbackServer.Respond = { _ in }) {
        guard let verifier = currentVerifier, let redirectURI = pendingRedirectURI else {
            fail("No pending authorization. Please click the link first.", respond: respond)
            return
        }

        isExchangingCode = true
        authError = nil

        var body: [String: Any] = [
            "code": code,
            "grant_type": "authorization_code",
            "client_id": Self.clientID,
            "redirect_uri": redirectURI,
            "code_verifier": verifier,
        ]
        if let state = state {
            body["state"] = state
        }

        URLSession.shared.dataTask(with: Self.makeTokenRequest(body: body)) { [weak self] data, response, error in
            DispatchQueue.main.async {
                guard let self = self else {
                    respond(.failed("CodeQuota is no longer waiting for this sign-in."))
                    return
                }
                self.isExchangingCode = false
                switch Self.credentials(fromExchange: data, response: response, error: error) {
                case .success(let credentials):
                    self.currentVerifier = nil
                    self.finishSignIn(with: credentials, respond: respond)
                case .failure(let failure):
                    self.fail(failure.message, respond: respond)
                }
            }
        }.resume()
    }

    private static func credentials(fromExchange data: Data?, response: URLResponse?, error: Error?) -> Result<OAuthCredentials, SignInFailure> {
        if let error = error {
            print("[Auth] exchangeCode network error: \(error)")
            return .failure(SignInFailure(message: "Network error: \(error.localizedDescription)"))
        }
        print("[Auth] exchangeCode HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")

        guard let data = data else {
            return .failure(SignInFailure(message: "No data received from server."))
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failure(SignInFailure(message: "Invalid response format."))
        }
        if let errorCode = json["error"] as? String {
            let description = json["error_description"] as? String ?? errorCode
            return .failure(SignInFailure(message: "Auth error: \(description)"))
        }
        guard let credentials = OAuthCredentials(tokenResponse: json) else {
            return .failure(SignInFailure(message: "Missing token fields in response. Keys: \(json.keys.sorted())"))
        }
        return .success(credentials)
    }

    private func finishSignIn(with credentials: OAuthCredentials, respond: @escaping OAuthLoopbackServer.Respond) {
        guard let onSignedIn = onSignedIn else {
            fail("CodeQuota is not ready to add an account.", respond: respond)
            return
        }
        onSignedIn(credentials) { [weak self] outcome in
            switch outcome {
            case .connected(let accountName):
                self?.isActive = false
                respond(.connected(accountName: accountName))
            case .rejected(let message):
                self?.fail(message, respond: respond)
            }
        }
    }

    private func fail(_ message: String, respond: OAuthLoopbackServer.Respond) {
        authError = message
        respond(.failed(message))
    }

    // MARK: - Token Refresh

    static func refreshCredentials(using refreshToken: String, completion: @escaping (OAuthCredentials?) -> Void) {
        let request = makeTokenRequest(body: [
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
            "client_id": clientID,
        ])

        URLSession.shared.dataTask(with: request) { data, response, error in
            DispatchQueue.main.async {
                if let error = error {
                    print("[Auth] refreshToken network error: \(error)")
                    completion(nil)
                    return
                }
                print("[Auth] refreshToken HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")

                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let refreshed = OAuthCredentials(tokenResponse: json, fallbackRefreshToken: refreshToken) else {
                    let bodyStr = data.flatMap { String(data: $0, encoding: .utf8) } ?? "(nil)"
                    print("[Auth] refreshToken failed. body: \(bodyStr.prefix(300))")
                    completion(nil)
                    return
                }
                print("[Auth] refreshToken success!")
                completion(refreshed)
            }
        }.resume()
    }

    // MARK: - Reset

    func resetSignIn() {
        stopLoopbackServer()
        isActive = false
        currentVerifier = nil
        pendingRedirectURI = nil
        authError = nil
    }
}
