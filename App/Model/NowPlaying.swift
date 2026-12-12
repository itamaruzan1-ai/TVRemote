import Foundation
import SwiftUI

struct NowPlayingItem: Equatable {
    var title: String
    var originalTitle: String?
    var subtitle: String?        // year, or "עונה 1 · פרק 3 – name"
    var overview: String?
    var posterURL: URL?
    var backdropURL: URL?
    var rating: Double?
    var genres: [String] = []
    var runtime: Int?
    var key: String              // identity, to avoid refetching
}

/// Figures out what is playing (Trakt "watching now", or the TV's media session via ADB)
/// and enriches it with Hebrew title, poster and synopsis from TMDB.
@MainActor
final class NowPlaying: ObservableObject {
    static let shared = NowPlaying()
    @Published private(set) var item: NowPlayingItem?
    @Published var traktStatus: String = ""

    private var timer: Timer?
    private var lastKey: String?
    private var store: Store { Store.shared }

    func start(remote: RemoteSession) {
        stop()
        guard store.nowPlaying else { item = nil; return }
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self, weak remote] _ in
            Task { @MainActor in
                guard let self, let remote else { return }
                await self.refresh(remote: remote)
            }
        }
        Task { await refresh(remote: remote) }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh(remote: RemoteSession) async {
        guard store.nowPlaying, remote.isConnected else { return }

        // 1) Trakt – Nuvio scrobbles there.
        if !store.traktAccess.isEmpty, let w = await traktWatching() {
            if w.key != lastKey {
                lastKey = w.key
                item = await enrich(w)
            }
            return
        }

        // 2) ADB – the media session of the app that is open.
        if store.useADB, let host = store.defaultDevice?.host,
           let title = await ADB.shared.mediaTitle(package: remote.currentApp, host: host) {
            let key = "adb:" + title
            if key != lastKey {
                lastKey = key
                let base = Watching(kind: "movie", title: Self.clean(title), year: nil, tmdb: nil, traktID: nil,
                                    season: nil, episode: nil, episodeTitle: nil, poster: nil, key: key)
                item = await enrich(base)
            }
            return
        }

        lastKey = nil
        item = nil
    }

    // MARK: Trakt

    struct Watching {
        var kind: String              // movie / episode
        var title: String
        var year: Int?
        var tmdb: Int?
        var traktID: Int?
        var season: Int?
        var episode: Int?
        var episodeTitle: String?
        var poster: URL?
        var key: String
    }

    private func traktRequest(_ path: String, method: String = "GET", body: [String: Any]? = nil, auth: Bool = true) -> URLRequest {
        var r = URLRequest(url: URL(string: "https://api.trakt.tv" + path)!, timeoutInterval: 12)
        r.httpMethod = method
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("2", forHTTPHeaderField: "trakt-api-version")
        r.setValue(store.traktClientID, forHTTPHeaderField: "trakt-api-key")
        r.setValue("TVRemote/1.0 (iPhone)", forHTTPHeaderField: "User-Agent")
        if auth, !store.traktAccess.isEmpty {
            r.setValue("Bearer \(store.traktAccess)", forHTTPHeaderField: "Authorization")
        }
        if let body { r.httpBody = try? JSONSerialization.data(withJSONObject: body) }
        return r
    }

    private func traktWatching(retry: Bool = true) async -> Watching? {
        let req = traktRequest("/users/me/watching?extended=images")
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              let http = resp as? HTTPURLResponse else { return nil }
        if http.statusCode == 401, retry, await refreshTraktToken() {
            return await traktWatching(retry: false)
        }
        guard http.statusCode == 200,
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = j["type"] as? String else { return nil }

        func poster(_ o: [String: Any]?) -> URL? {
            guard let imgs = o?["images"] as? [String: Any],
                  let p = (imgs["poster"] as? [String])?.first else { return nil }
            return URL(string: p.hasPrefix("http") ? p : "https://" + p)
        }

        if type == "episode", let show = j["show"] as? [String: Any], let ep = j["episode"] as? [String: Any] {
            let ids = show["ids"] as? [String: Any]
            let s = ep["season"] as? Int, e = ep["number"] as? Int
            return Watching(kind: "episode", title: show["title"] as? String ?? "",
                            year: show["year"] as? Int, tmdb: ids?["tmdb"] as? Int, traktID: ids?["trakt"] as? Int,
                            season: s, episode: e, episodeTitle: ep["title"] as? String,
                            poster: poster(show), key: "ep:\(ids?["trakt"] ?? 0):\(s ?? 0):\(e ?? 0)")
        }
        if let movie = j["movie"] as? [String: Any] {
            let ids = movie["ids"] as? [String: Any]
            return Watching(kind: "movie", title: movie["title"] as? String ?? "",
                            year: movie["year"] as? Int, tmdb: ids?["tmdb"] as? Int, traktID: ids?["trakt"] as? Int,
                            season: nil, episode: nil, episodeTitle: nil,
                            poster: poster(movie), key: "mv:\(ids?["trakt"] ?? 0)")
        }
        return nil
    }

    private func refreshTraktToken() async -> Bool {
        guard !store.traktRefresh.isEmpty else { return false }
        let req = traktRequest("/oauth/token", method: "POST", body: [
            "refresh_token": store.traktRefresh, "client_id": store.traktClientID,
            "client_secret": store.traktSecret, "redirect_uri": "urn:ietf:wg:oauth:2.0:oob",
            "grant_type": "refresh_token"], auth: false)
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = j["access_token"] as? String else { return false }
        store.traktAccess = access
        if let r = j["refresh_token"] as? String { store.traktRefresh = r }
        return true
    }

    /// Device login: returns (user code, url) and keeps polling until approved.
    func traktLogin(onCode: @escaping (String, String) -> Void) async -> Bool {
        guard !store.traktClientID.isEmpty, !store.traktSecret.isEmpty else {
            traktStatus = "חסרים Client ID ו-Client Secret"
            return false
        }
        let req = traktRequest("/oauth/device/code", method: "POST", body: ["client_id": store.traktClientID], auth: false)
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let device = j["device_code"] as? String,
              let user = j["user_code"] as? String else {
            traktStatus = "Trakt לא קיבל את ה-Client ID – בדוק אותו"
            return false
        }
        let url = j["verification_url"] as? String ?? "https://trakt.tv/activate"
        let interval = j["interval"] as? Double ?? 5
        let expires = Date().addingTimeInterval(j["expires_in"] as? Double ?? 600)
        onCode(user, url)
        traktStatus = "ממתין לאישור ב-Trakt…"
        while Date() < expires {
            try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            let poll = traktRequest("/oauth/device/token", method: "POST", body: [
                "code": device, "client_id": store.traktClientID, "client_secret": store.traktSecret], auth: false)
            guard let (pd, pr) = try? await URLSession.shared.data(for: poll),
                  let code = (pr as? HTTPURLResponse)?.statusCode else { continue }
            if code == 200, let t = try? JSONSerialization.jsonObject(with: pd) as? [String: Any],
               let access = t["access_token"] as? String {
                store.traktAccess = access
                store.traktRefresh = t["refresh_token"] as? String ?? ""
                traktStatus = "מחובר ל-Trakt ✓"
                return true
            }
            if code == 400 { continue }                 // still waiting
            if code == 429 { try? await Task.sleep(nanoseconds: 2_000_000_000); continue }
            traktStatus = code == 418 ? "ההתחברות נדחתה" : "ההתחברות נכשלה (\(code))"
            return false
        }
        traktStatus = "הקוד פג תוקף, נסה שוב"
        return false
    }

    func traktLogout() {
        store.traktAccess = ""
        store.traktRefresh = ""
        traktStatus = ""
        item = nil
        lastKey = nil
    }

    // MARK: TMDB

    private func tmdb(_ path: String, _ query: [String: String] = [:]) async -> [String: Any]? {
        let key = store.tmdbKey.trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { return nil }
        var comps = URLComponents(string: "https://api.themoviedb.org/3" + path)!
        var items = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        let bearer = key.count > 40
        if !bearer { items.append(URLQueryItem(name: "api_key", value: key)) }
        comps.queryItems = items
        var r = URLRequest(url: comps.url!, timeoutInterval: 12)
        if bearer { r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        guard let (data, resp) = try? await URLSession.shared.data(for: r),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private func img(_ path: Any?, _ size: String) -> URL? {
        guard let p = path as? String, !p.isEmpty else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/\(size)\(p)")
    }

    private func enrich(_ w: Watching) async -> NowPlayingItem {
        var item = NowPlayingItem(title: w.title, subtitle: w.year.map(String.init), posterURL: w.poster, key: w.key)
        if w.kind == "episode", let s = w.season, let e = w.episode {
            item.subtitle = "עונה \(s) · פרק \(e)" + (w.episodeTitle.map { " – \($0)" } ?? "")
        }

        var tmdbID = w.tmdb
        var isTV = w.kind == "episode"
        if tmdbID == nil, let found = await tmdb("/search/multi", ["query": w.title, "language": "he-IL"]),
           let results = found["results"] as? [[String: Any]],
           let first = results.first(where: { ($0["media_type"] as? String) == "movie" || ($0["media_type"] as? String) == "tv" }) {
            tmdbID = first["id"] as? Int
            isTV = (first["media_type"] as? String) == "tv"
        }

        if let id = tmdbID, let d = await tmdb(isTV ? "/tv/\(id)" : "/movie/\(id)", ["language": "he-IL"]) {
            let heTitle = (d[isTV ? "name" : "title"] as? String) ?? w.title
            item.title = heTitle
            let orig = d[isTV ? "original_name" : "original_title"] as? String
            item.originalTitle = (orig != heTitle) ? orig : nil
            item.overview = (d["overview"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            item.posterURL = img(d["poster_path"], "w500") ?? item.posterURL
            item.backdropURL = img(d["backdrop_path"], "w780")
            item.rating = d["vote_average"] as? Double
            item.genres = (d["genres"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
            item.runtime = d["runtime"] as? Int
            if !isTV, let date = d["release_date"] as? String, date.count >= 4 { item.subtitle = String(date.prefix(4)) }

            if isTV, let s = w.season, let e = w.episode,
               let ep = await tmdb("/tv/\(id)/season/\(s)/episode/\(e)", ["language": "he-IL"]) {
                let name = (ep["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? w.episodeTitle
                item.subtitle = "עונה \(s) · פרק \(e)" + (name.map { " – \($0)" } ?? "")
                if let o = ep["overview"] as? String, !o.isEmpty { item.overview = o }
            }
            if item.overview == nil, let en = await tmdb(isTV ? "/tv/\(id)" : "/movie/\(id)", ["language": "en-US"]),
               let o = en["overview"] as? String, !o.isEmpty {
                item.overview = o
            }
        } else if let tid = w.traktID, !store.traktClientID.isEmpty {
            // No TMDB key: Hebrew translation from Trakt itself.
            let path = w.kind == "episode" ? "/shows/\(tid)/translations/he" : "/movies/\(tid)/translations/he"
            if let (data, resp) = try? await URLSession.shared.data(for: traktRequest(path, auth: false)),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
               let t = arr.first {
                if let ht = t["title"] as? String, !ht.isEmpty { item.originalTitle = w.title; item.title = ht }
                if let o = t["overview"] as? String, !o.isEmpty { item.overview = o }
            }
        }
        return item
    }

    /// "X-Men.Apocalypse.2016.1080p.BluRay" → "X-Men Apocalypse"
    static func clean(_ s: String) -> String {
        var t = s
        if !t.contains(" ") { t = t.replacingOccurrences(of: ".", with: " ").replacingOccurrences(of: "_", with: " ") }
        if let re = try? NSRegularExpression(pattern: "\\s[\\(\\[]?(19|20)\\d{2}[\\)\\]]?(\\s.*)?$"),
           let m = re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
           let r = Range(m.range, in: t) {
            t = String(t[..<r.lowerBound])
        }
        return t.trimmingCharacters(in: .whitespaces)
    }
}
