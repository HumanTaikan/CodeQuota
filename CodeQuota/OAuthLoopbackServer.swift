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

final class OAuthLoopbackServer {
    static let callbackPath = "/callback"

    private static let maxRequestBytes = 16_384
    private static let successPage = page(title: "Signed in to CodeQuota", message: "You can close this tab.")
    private static let failurePage = page(title: "CodeQuota sign-in failed", message: "Return to CodeQuota and try again.")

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
               onCallback: @escaping (Result<OAuthCallback, OAuthCallback.ParseError>) -> Void) {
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
                        onCallback: @escaping (Result<OAuthCallback, OAuthCallback.ParseError>) -> Void) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: Self.maxRequestBytes) { [weak self] data, _, _, _ in
            let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            guard let self = self else {
                connection.cancel()
                return
            }
            let parsed = OAuthCallback.parse(httpRequest: request, expectedState: self.expectedState)
            Self.respond(on: connection, to: parsed)

            guard !self.hasDeliveredCallback else { return }
            if case .failure(.ignored) = parsed { return }
            self.hasDeliveredCallback = true
            DispatchQueue.main.async { onCallback(parsed) }
        }
    }

    private static func respond(on connection: NWConnection, to parsed: Result<OAuthCallback, OAuthCallback.ParseError>) {
        let status: String
        let body: String
        switch parsed {
        case .success:
            (status, body) = ("200 OK", successPage)
        case .failure(.ignored):
            (status, body) = ("404 Not Found", "")
        case .failure(.authorizationDenied):
            (status, body) = ("400 Bad Request", failurePage)
        }

        let response = "HTTP/1.1 \(status)\r\n"
            + "Content-Type: text/html; charset=utf-8\r\n"
            + "Content-Length: \(body.utf8.count)\r\n"
            + "Connection: close\r\n\r\n"
            + body
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private static func page(title: String, message: String) -> String {
        "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><title>\(title)</title></head>"
            + "<body style=\"font-family:-apple-system,sans-serif;text-align:center;padding-top:4em\">"
            + "<h2>\(title)</h2><p>\(message)</p></body></html>"
    }
}
