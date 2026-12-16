import Foundation
import Network

struct OAuthCallback: Equatable {
    let code: String
    let state: String

    enum ParseError: Error, Equatable {
        case ignored
        case authorizationDenied(String)
    }

    static func parse(httpRequest: String, expectedState: String) -> Result<OAuthCallback, ParseError> {
        let requestLine = httpRequest.components(separatedBy: "\r\n").first ?? ""
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2, parts[0] == "GET",
              let components = URLComponents(string: String(parts[1])),
              components.path == OAuthLoopbackServer.callbackPath else {
            return .failure(.ignored)
        }

        let queryItems = components.queryItems ?? []
        func value(_ name: String) -> String? {
            queryItems.first { $0.name == name }?.value
        }

        guard value("state") == expectedState else {
            return .failure(.ignored)
        }
        if let error = value("error") {
            return .failure(.authorizationDenied(value("error_description") ?? error))
        }
        guard let code = value("code") else {
            return .failure(.ignored)
        }
        return .success(OAuthCallback(code: code, state: expectedState))
    }
}

struct OAuthResultPage: Equatable {
    let succeeded: Bool
    let title: String
    let message: String
    let hint: String

    static func connected(accountName: String) -> OAuthResultPage {
        OAuthResultPage(succeeded: true, title: "You're connected",
                        message: "\(accountName) is now tracked in CodeQuota.", hint: "You can close this tab.")
    }

    static func failed(_ reason: String) -> OAuthResultPage {
        OAuthResultPage(succeeded: false, title: "Sign-in didn't finish",
                        message: reason, hint: "Return to CodeQuota and try again.")
    }

    var html: String {
        let badgeClass = succeeded ? "badge" : "badge fail"
        let iconPath = succeeded ? "M5 12.5l4.5 4.5L19 7.5" : "M7 7l10 10M17 7L7 17"
        return """
        <!DOCTYPE html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width">
        <title>\(Self.escaped(title)) · CodeQuota</title><style>
        body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;
          background:#1f1f1f;color:#f2f2f2;font-family:-apple-system,BlinkMacSystemFont,sans-serif}
        .card{text-align:center;max-width:360px;padding:44px 52px;border-radius:20px;background:#262626;
          border:1px solid rgba(255,255,255,.06);box-shadow:0 24px 64px rgba(0,0,0,.45)}
        .brand{font-size:11px;font-weight:600;letter-spacing:2.5px;color:rgba(255,255,255,.35);margin-bottom:24px}
        .badge{width:56px;height:56px;margin:0 auto 20px;border-radius:50%;display:flex;align-items:center;
          justify-content:center;background:rgba(125,107,245,.16);color:#7d6bf5}
        .badge.fail{background:rgba(255,99,99,.13);color:#ff6363}
        h1{font-size:20px;font-weight:600;margin:0 0 10px}
        p{font-size:14px;line-height:1.5;color:rgba(255,255,255,.62);margin:0}
        .hint{margin-top:24px;font-size:12px;color:rgba(255,255,255,.3)}
        </style></head><body><div class="card">
        <div class="brand">CODEQUOTA</div>
        <div class="\(badgeClass)"><svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="currentColor"
          stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"><path d="\(iconPath)"/></svg></div>
        <h1>\(Self.escaped(title))</h1><p>\(Self.escaped(message))</p><p class="hint">\(Self.escaped(hint))</p>
        </div></body></html>
        """
    }

    static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }
}

final class OAuthLoopbackServer {
    typealias Respond = (OAuthResultPage) -> Void
    static let callbackPath = "/callback"

    private static let maxRequestBytes = 16_384
    private static let duplicateRequestPage = OAuthResultPage.failed("This sign-in was already handled.")

    private let listener: NWListener
    private let expectedState: String
    private let queue = DispatchQueue(label: "com.codequota.oauth-loopback")
    private var hasDeliveredCallback = false

    init(expectedState: String) throws {
        self.expectedState = expectedState
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        listener = try NWListener(using: parameters)
    }

    func start(onReady: @escaping (UInt16) -> Void,
               onFailure: @escaping (Error) -> Void,
               onCallback: @escaping (Result<OAuthCallback, OAuthCallback.ParseError>, @escaping Respond) -> Void) {
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                guard let port = self?.listener.port?.rawValue else { return }
                DispatchQueue.main.async { onReady(port) }
            case .failed(let error):
                DispatchQueue.main.async { onFailure(error) }
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection, onCallback: onCallback)
        }
        listener.start(queue: queue)
    }

    func stop() {
        listener.cancel()
    }

    private func handle(_ connection: NWConnection,
                        onCallback: @escaping (Result<OAuthCallback, OAuthCallback.ParseError>, @escaping Respond) -> Void) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: Self.maxRequestBytes) { [weak self] data, _, _, _ in
            let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            guard let self = self else {
                connection.cancel()
                return
            }
            let parsed = OAuthCallback.parse(httpRequest: request, expectedState: self.expectedState)

            if case .failure(.ignored) = parsed {
                Self.send(status: "404 Not Found", body: "", on: connection)
                return
            }
            guard !self.hasDeliveredCallback else {
                Self.send(Self.duplicateRequestPage, on: connection)
                return
            }
            self.hasDeliveredCallback = true
            let respond: Respond = { page in Self.send(page, on: connection) }
            DispatchQueue.main.async { onCallback(parsed, respond) }
        }
    }

    private static func send(_ page: OAuthResultPage, on connection: NWConnection) {
        send(status: page.succeeded ? "200 OK" : "400 Bad Request", body: page.html, on: connection)
    }

    private static func send(status: String, body: String, on connection: NWConnection) {
        let response = "HTTP/1.1 \(status)\r\n"
            + "Content-Type: text/html; charset=utf-8\r\n"
            + "Content-Length: \(body.utf8.count)\r\n"
            + "Connection: close\r\n\r\n"
            + body
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}
