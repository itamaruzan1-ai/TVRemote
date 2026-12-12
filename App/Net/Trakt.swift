import Foundation
import CryptoKit
import AuthenticationServices
import SwiftUI

/// Trakt API + sign-in with PKCE (Trakt no longer issues a Client Secret for new apps).
@MainActor
enum Trakt {
    static let redirect = "tvremote://trakt"
    private static var store: Store { Store.shared }

    static func request(_ path: String, method: String = "GET", body: [String: Any]? = nil,
                        auth: Bool = true, base: String = "https://api.trakt.tv") -> URLRequest {
        var r = URLRequest(url: URL(string: base + path)!, timeoutInterval: 12)
        r.httpMethod = method
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("2", forHTTPHeaderField: "trakt-api-version")
        r.setValue(store.traktClientID.trimmingCharacters(in: .whitespaces), forHTTPHeaderField: "trakt-api-key")
        r.setValue("TVRemote/1.0 (iPhone)", forHTTPHeaderField: "User-Agent")
        if auth, !store.traktAccess.isEmpty {
            r.setValue("Bearer \(store.traktAccess)", forHTTPHeaderField: "Authorization")
        }
        if let body { r.httpBody = try? JSONSerialization.data(withJSONObject: body) }
        return r
    }

    /// GET with automatic token refresh. Returns (data, status).
    static func get(_ path: String, auth: Bool = true) async -> (Data, Int)? {
        guard let (d, resp) = try? await URLSession.shared.data(for: request(path, auth: auth)),
              let code = (resp as? HTTPURLResponse)?.statusCode else { return nil }
        if code == 401, auth, await refresh(),
           let (d2, r2) = try? await URLSession.shared.data(for: request(path, auth: auth)),
           let c2 = (r2 as? HTTPURLResponse)?.statusCode {
            return (d2, c2)
        }
        return (d, code)
    }

    static func getArray(_ path: String) async -> [[String: Any]]? {
        guard let (d, code) = await get(path), code == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: d) as? [[String: Any]]
    }

    private static func tokenRequest(_ body: [String: Any]) async -> Bool {
        var b = body
        b["client_id"] = store.traktClientID.trimmingCharacters(in: .whitespaces)
        b["redirect_uri"] = redirect
        if !store.traktSecret.isEmpty { b["client_secret"] = store.traktSecret }
        let req = request("/oauth/token", method: "POST", body: b, auth: false, base: "https://auth.trakt.tv")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = j["access_token"] as? String else { return false }
        store.traktAccess = access
        if let r = j["refresh_token"] as? String { store.traktRefresh = r }
        return true
    }

    static func refresh() async -> Bool {
        guard !store.traktRefresh.isEmpty else { return false }
        return await tokenRequest(["grant_type": "refresh_token", "refresh_token": store.traktRefresh])
    }

    /// Opens Trakt's sign-in page; returns nil on success or an error message.
    static func login(using session: WebAuthenticationSession) async -> String? {
        let cid = store.traktClientID.trimmingCharacters(in: .whitespaces)
        guard !cid.isEmpty else { return "חסר Client ID" }

        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let verifier = String((0..<64).map { _ in chars.randomElement()! })
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let state = UUID().uuidString

        var c = URLComponents(string: "https://auth.trakt.tv/oauth/authorize")!
        c.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: cid),
            URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
        ]
        let callback: URL
        do {
            callback = try await session.authenticate(using: c.url!, callbackURLScheme: "tvremote",
                                                      preferredBrowserSession: .shared)
        } catch {
            return "ההתחברות בוטלה"
        }
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let err = items.first(where: { $0.name == "error_description" || $0.name == "error" })?.value {
            return "Trakt: \(err)"
        }
        guard items.first(where: { $0.name == "state" })?.value == state,
              let code = items.first(where: { $0.name == "code" })?.value else {
            return "לא התקבל קוד מ-Trakt"
        }
        let ok = await tokenRequest(["grant_type": "authorization_code", "code": code, "code_verifier": verifier])
        return ok ? nil : "Trakt לא אישר את הכניסה – בדוק שה-Redirect URI באפליקציה ב-Trakt הוא \(redirect)"
    }
}
