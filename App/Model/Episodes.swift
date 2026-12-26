import Foundation

struct Episode: Identifiable, Hashable {
    let season: Int
    let number: Int
    var name: String? = nil
    var date: String? = nil         // 2026-12-26
    var minutes: Int? = nil
    var still: URL? = nil

    var id: String { "\(season):\(number)" }
    var label: String { "עונה \(season) · פרק \(number)" }

    var aired: Bool {
        guard let date, !date.isEmpty else { return false }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: date).map { $0 <= Date() } ?? false
    }

    /// 2026-12-26 → 26.12.2026
    var shortDate: String? {
        guard let p = date?.split(separator: "-"), p.count == 3, let m = Int(p[1]), let d = Int(p[2]) else { return nil }
        return "\(d).\(m).\(p[0])"
    }
}

@MainActor
enum Episodes {
    private static var cache: [String: [Episode]] = [:]

    /// Numbers of the seasons in a TMDB series page, without the specials.
    static func seasons(in details: [String: Any]) -> [Int] {
        (details["seasons"] as? [[String: Any]] ?? []).compactMap { s in
            guard let n = s["season_number"] as? Int, n > 0, (s["episode_count"] as? Int ?? 0) > 0 else { return nil }
            return n
        }.sorted()
    }

    /// nil = the request failed.
    static func load(show: Int, season: Int) async -> [Episode]? {
        let key = "\(show):\(season)"
        if let hit = cache[key] { return hit }
        guard let d = await TMDB.get("/tv/\(show)/season/\(season)?language=he-IL"),
              let list = d["episodes"] as? [[String: Any]] else { return nil }
        var out: [Episode] = list.compactMap { e in
            guard let n = e["episode_number"] as? Int else { return nil }
            return Episode(season: season, number: n, name: realName(e["name"] as? String), date: e["air_date"] as? String,
                           minutes: e["runtime"] as? Int,
                           still: (e["still_path"] as? String).flatMap { URL(string: "https://image.tmdb.org/t/p/w300\($0)") })
        }
        // No Hebrew name: the English one is better than "פרק 5".
        if out.contains(where: { $0.name == nil }), let en = await TMDB.get("/tv/\(show)/season/\(season)?language=en-US"),
           let names = en["episodes"] as? [[String: Any]] {
            for i in out.indices where out[i].name == nil {
                out[i].name = realName(names.first { $0["episode_number"] as? Int == out[i].number }?["name"] as? String)
            }
        }
        cache[key] = out
        return out
    }

    private static func realName(_ s: String?) -> String? {
        guard let s, !s.isEmpty, s.range(of: #"^(פרק|Episode)\s*\d+$"#, options: .regularExpression) == nil else { return nil }
        return s
    }

    // MARK: the last one watched

    /// Written down when the remote sees an episode playing. It checks what plays anyway, so this costs no battery.
    static func remember(show: Int, season: Int, number: Int) {
        UserDefaults.standard.set("\(season):\(number)", forKey: "lastEpisode.\(show)")
    }

    static func last(show: Int) -> Episode? {
        let p = (UserDefaults.standard.string(forKey: "lastEpisode.\(show)") ?? "").split(separator: ":").compactMap { Int($0) }
        return p.count == 2 ? Episode(season: p[0], number: p[1]) : nil
    }

    /// How Nuvio names the title and what to play in it: by IMDb when there is one, since most sources know only that.
    static func ids(for m: MediaMatch, _ e: Episode?) async -> (content: String, video: String)? {
        var content = m.imdb
        if content == nil, let id = m.tmdb {
            content = (await TMDB.get("/\(m.type == "series" ? "tv" : "movie")/\(id)/external_ids"))?["imdb_id"] as? String
            if content?.hasPrefix("tt") != true { content = "tmdb:\(id)" }
        }
        guard let content else { return nil }
        return (content, e.map { "\(content):\($0.season):\($0.number)" } ?? content)
    }
}
