import Foundation

struct Episode: Identifiable, Hashable {
    let season: Int
    let number: Int
    var name: String? = nil
    var date: String? = nil         // 2026-12-26
    var minutes: Int? = nil
    var still: URL? = nil
    var story: String? = nil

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
                           still: (e["still_path"] as? String).flatMap { URL(string: "https://image.tmdb.org/t/p/w300\($0)") },
                           story: (e["overview"] as? String).flatMap { $0.isEmpty ? nil : $0 })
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

    /// The names that nobody wrote in Hebrew are translated, a few at a time, and remembered.
    static func hebrew(show: Int, season: Int, each: ([Episode]) -> Void) async {
        let key = "\(show):\(season)"
        let left = (cache[key] ?? []).filter { $0.name.map { !HebrewText.isHebrew($0) && $0.contains(where: \.isLetter) } ?? false }
        for start in stride(from: 0, to: left.count, by: 4) {
            guard !Task.isCancelled else { return }
            let part = Array(left[start..<min(start + 4, left.count)])
            let new = await withTaskGroup(of: (Int, String?).self) { g in
                for e in part { g.addTask { (e.number, await HebrewText.name(e.name ?? "")) } }
                var out: [Int: String] = [:]
                for await (n, s) in g { out[n] = s }
                return out
            }
            guard !new.isEmpty, var list = cache[key] else { return }       // the service doesn't answer now
            for i in list.indices { if let s = new[list[i].number] { list[i].name = s } }
            cache[key] = list
            each(list)
        }
    }

    /// Without "פרק 1" in it, alone or before the name itself: the number is always written beside it anyway.
    private static func realName(_ s: String?) -> String? {
        guard let s else { return nil }
        let own = s.replacingOccurrences(of: #"^\s*(עונה\s*\d+\s*[-–—:,.|·]?\s*)?(פרק|Episode)\s*\d+\s*([-–—:,.|·]+\s*|$)"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespaces)
        return own.isEmpty ? nil : own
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

    /// What Nuvio needs to start a title without its page: names, and the pictures for the loading screen.
    struct Target {
        var content: String
        var video: String
        var logo: String?
        var backdrop: String?
    }

    /// By IMDb number when there is one, since most sources know only that. One request brings everything.
    static func target(for m: MediaMatch, _ e: Episode?) async -> Target? {
        var content = m.imdb, logo = m.logo?.absoluteString, backdrop: String?
        if let id = m.tmdb {
            let d = await TMDB.get("/\(m.type == "series" ? "tv" : "movie")/\(id)?append_to_response=external_ids,images&include_image_language=he,en,null")
            if content == nil { content = (d?["external_ids"] as? [String: Any])?["imdb_id"] as? String }
            if content?.hasPrefix("tt") != true { content = "tmdb:\(id)" }
            if let b = d?["backdrop_path"] as? String { backdrop = "https://image.tmdb.org/t/p/w1280\(b)" }
            if let art = TitleLogo.pick(d?["images"], orEnglish: true) { logo = "https://image.tmdb.org/t/p/w500\(art.path)" }
        }
        guard let content else { return nil }
        if logo == nil, content.hasPrefix("tt") { logo = "https://images.metahub.space/logo/medium/\(content)/img" }
        return Target(content: content, video: e.map { "\(content):\($0.season):\($0.number)" } ?? content,
                      logo: logo, backdrop: backdrop)
    }
}
