import Foundation

/// The top tens the streaming services publish themselves, from the Streaming Availability API (movieofthenight.com).
/// The owner's free key is built in, by his choice; another one can be typed in the settings.
/// A free key allows 1,000 questions a month, and three apps share it, so each list is asked for once in two days.
actor TopCharts {
    static let shared = TopCharts()
    static let keyName = "topChartsKey"
    private static let builtIn = "motn-key-v4-y7v1mnv12moVLdz8TrKkfXBnRSQzR3a5"
    static var key: String {
        let typed = (UserDefaults.standard.string(forKey: keyName) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? builtIn : typed
    }

    struct Entry: Codable, Sendable { let place: Int; let tmdb: Int }
    struct Chart: Codable, Sendable {
        var date: Date
        var country: String
        var items: [Entry]
        var trouble: String?
    }

    /// The service's name there, and the country whose list is asked for: Israel where there is one.
    static let services: [String: (id: String, country: String)] = [
        "netflix": ("netflix", "il"), "prime": ("prime", "il"), "hbo": ("hbo", "il"), "apple": ("apple", "il"),
        "disney": ("disney", "us"), "paramount": ("paramount", "us"), "hulu": ("hulu", "us"), "peacock": ("peacock", "us"),
    ]

    private var kept: [String: Chart]
    private var running: [String: Task<Chart, Never>] = [:]
    private static let store = "topChartsKept"

    init() {
        kept = UserDefaults.standard.data(forKey: Self.store).flatMap { try? JSONDecoder().decode([String: Chart].self, from: $0) } ?? [:]
    }

    func chart(_ hub: String, movies: Bool, again: Bool = false) async -> Chart? {
        guard let s = Self.services[hub], !Self.key.isEmpty else { return nil }
        let name = hub + (movies ? "|movie" : "|series")
        // A list holds for two days; after a failure, an hour passes before asking again.
        if !again, let k = kept[name], Date().timeIntervalSince(k.date) < (k.trouble == nil ? 46 : 1) * 3600 { return k }
        if let r = running[name] { return await r.value }
        let work = Task { await Self.fetch(s.id, s.country, movies: movies) }
        running[name] = work
        var got = await work.value
        running[name] = nil
        // Yesterday's list is better than none.
        if got.trouble != nil, let old = kept[name], !old.items.isEmpty, Date().timeIntervalSince(old.date) < 4 * 86400 { got.items = old.items }
        kept[name] = got
        if let d = try? JSONEncoder().encode(kept) { UserDefaults.standard.set(d, forKey: Self.store) }
        return got
    }

    /// The best place of a title in the rankings that are here anyway.
    func place(of tmdb: Int, movies: Bool) -> (hub: String, place: Int)? {
        let end = movies ? "|movie" : "|series"
        return kept.compactMap { name, chart -> (hub: String, place: Int)? in
            guard name.hasSuffix(end), Date().timeIntervalSince(chart.date) < 4 * 86400, let e = chart.items.first(where: { $0.tmdb == tmdb }) else { return nil }
            return (String(name.dropLast(end.count)), e.place)
        }
        .min { ($0.place, $0.hub) < ($1.place, $1.hub) }
    }

    /// With another key everything is asked anew.
    func forget() {
        kept = [:]
        UserDefaults.standard.removeObject(forKey: Self.store)
    }

    private static func fetch(_ service: String, _ country: String, movies: Bool) async -> Chart {
        var out = Chart(date: Date(), country: country, items: [])
        guard let url = URL(string: "https://api.movieofthenight.com/v4/shows/top?country=\(country)&service=\(service)&show_type=\(movies ? "movie" : "series")") else { return out }
        var r = URLRequest(url: url, timeoutInterval: 15)
        r.setValue(key, forHTTPHeaderField: "X-API-Key")
        guard let (d, resp) = try? await URLSession.shared.data(for: r) else {
            out.trouble = "אין חיבור"
            return out
        }
        switch (resp as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: break
        case 401, 403: out.trouble = "המפתח לא התקבל"; return out
        case 429: out.trouble = "נגמרה המכסה החודשית"; return out
        case let code: out.trouble = "שגיאה \(code)"; return out
        }
        let j = try? JSONSerialization.jsonObject(with: d)
        let list = (j as? [[String: Any]]) ?? ((j as? [String: Any])?["shows"] as? [[String: Any]]) ?? []
        for (i, show) in list.prefix(10).enumerated() {
            // "movie/238", "tv/1396"
            guard let t = show["tmdbId"] as? String, t.hasPrefix(movies ? "movie/" : "tv/"), let id = t.split(separator: "/").last.flatMap({ Int($0) }) else { continue }
            out.items.append(Entry(place: i + 1, tmdb: id))
        }
        if out.items.isEmpty { out.trouble = "אין דירוג לשירות הזה" }
        return out
    }
}
