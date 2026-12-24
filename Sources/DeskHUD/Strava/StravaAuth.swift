import Foundation
import Network
import AppKit

/// Credentials and tokens stored in ~/Library/Application Support/DeskHUD/strava.json (mode 600).
struct StravaCredentials: Codable {
    var clientId: String
    var clientSecret: String
    var accessToken: String?
    var refreshToken: String?
    var expiresAt: Int?
    var athleteId: Int?
    var athleteName: String?

    static var fileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DeskHUD/strava.json")
    }

    static func load() -> StravaCredentials? {
        guard let d = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(StravaCredentials.self, from: d)
    }

    func save() {
        let url = Self.fileURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let d = try? JSONEncoder().encode(self) else { return }
        FileManager.default.createFile(atPath: url.path, contents: d, attributes: [.posixPermissions: 0o600])
    }

    static func delete() { try? FileManager.default.removeItem(at: fileURL) }
}

enum StravaError: LocalizedError {
    case notConnected, http(Int, String), cancelled
    var errorDescription: String? {
        switch self {
        case .notConnected: L("Strava is not connected", "Strava no está conectado")
        case .http(let c, let m): L("Strava replied", "Strava respondió") + " \(c): \(m)"
        case .cancelled: L("Connection cancelled", "Conexión cancelada")
        }
    }
}

enum StravaAuth {
    static let port: UInt16 = 8723
    static var redirectURI: String { "http://localhost:\(port)/callback" }

    /// OAuth flow: opens the browser and waits for the code on localhost.
    static func authorize(clientId: String, clientSecret: String) async throws -> StravaCredentials {
        let state = UUID().uuidString
        var c = URLComponents(string: "https://www.strava.com/oauth/authorize")!
        c.queryItems = [
            .init(name: "client_id", value: clientId),
            .init(name: "response_type", value: "code"),
            .init(name: "redirect_uri", value: redirectURI),
            .init(name: "approval_prompt", value: "auto"),
            .init(name: "scope", value: "read,activity:read_all"),
            .init(name: "state", value: state),
        ]
        let code = try await CallbackServer.waitForCode(port: port, state: state) {
            NSWorkspace.shared.open(c.url!)
        }
        let tok = try await tokenRequest([
            "client_id": clientId, "client_secret": clientSecret,
            "code": code, "grant_type": "authorization_code",
        ])
        var creds = StravaCredentials(clientId: clientId, clientSecret: clientSecret)
        creds.accessToken = tok.access_token
        creds.refreshToken = tok.refresh_token
        creds.expiresAt = tok.expires_at
        creds.athleteId = tok.athlete?.id
        creds.athleteName = tok.athlete?.firstname
        creds.save()
        return creds
    }

    /// Returns a valid access token, refreshing it if it expires in under 5 min.
    static func validToken(_ creds: inout StravaCredentials) async throws -> String {
        if let t = creds.accessToken, let exp = creds.expiresAt, exp > Int(Date().timeIntervalSince1970) + 300 { return t }
        guard let refresh = creds.refreshToken else { throw StravaError.notConnected }
        let tok = try await tokenRequest([
            "client_id": creds.clientId, "client_secret": creds.clientSecret,
            "refresh_token": refresh, "grant_type": "refresh_token",
        ])
        creds.accessToken = tok.access_token
        creds.refreshToken = tok.refresh_token
        creds.expiresAt = tok.expires_at
        creds.save()
        return tok.access_token
    }

    private static func tokenRequest(_ form: [String: String]) async throws -> StravaTokenResponse {
        var req = URLRequest(url: URL(string: "https://www.strava.com/oauth/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var c = URLComponents()
        c.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
        req.httpBody = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw StravaError.http(code, String(data: data, encoding: .utf8)?.prefix(200).description ?? "") }
        return try JSONDecoder().decode(StravaTokenResponse.self, from: data)
    }
}

/// Tiny HTTP server on 127.0.0.1 that receives Strava's redirect once.
private final class CallbackServer {
    static func waitForCode(port: UInt16, state: String, onReady: @escaping () -> Void) async throws -> String {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        let listener = try NWListener(using: params)
        let queue = DispatchQueue(label: "deskhud.oauth")

        return try await withCheckedThrowingContinuation { cont in
            var finished = false
            func finish(_ r: Result<String, Error>) {
                guard !finished else { return }
                finished = true
                listener.cancel()
                cont.resume(with: r)
            }
            listener.stateUpdateHandler = { st in
                switch st {
                case .ready: DispatchQueue.main.async(execute: onReady)
                case .failed(let e): finish(.failure(e))
                default: break
                }
            }
            listener.newConnectionHandler = { conn in
                conn.start(queue: queue)
                conn.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, _ in
                    let req = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                    let path = req.split(separator: " ").dropFirst().first.map(String.init) ?? ""
                    let items = URLComponents(string: "http://localhost\(path)")?.queryItems ?? []
                    let code = items.first { $0.name == "code" }?.value
                    let ok = code != nil && items.first { $0.name == "state" }?.value == state
                    let msg = ok ? L("✅ DeskHUD is connected to Strava. You can close this tab.", "✅ DeskHUD conectado con Strava. Ya puedes cerrar esta pestaña.")
                                 : L("❌ Could not connect (access denied or invalid link).", "❌ No se pudo conectar (acceso denegado o enlace no válido).")
                    let body = "<html><meta charset=utf-8><body style='font:16px -apple-system;background:#0b0b12;color:#fff;display:grid;place-items:center;height:100vh'>\(msg)</body></html>"
                    let resp = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                    conn.send(content: resp.data(using: .utf8), completion: .contentProcessed { _ in conn.cancel() })
                    if path.hasPrefix("/callback") {
                        finish(ok ? .success(code!) : .failure(StravaError.cancelled))
                    }
                }
            }
            listener.start(queue: queue)
            // Time limit to authorize: 5 minutes
            queue.asyncAfter(deadline: .now() + 300) { finish(.failure(StravaError.cancelled)) }
        }
    }
}
