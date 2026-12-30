import Foundation

/// What is new about the titles on the page. `labels` stand at the foot of the leading posters: a new season, a new episode, a new title.
@MainActor
final class Novelty: ObservableObject {
    static let shared = Novelty()

    struct News: Sendable {
        var label: String?          // "עונה חדשה"
        var line: String?           // "מקום 1 ב-Apple TV · פרק חדש ביום רביעי"
        var backdrop: URL?
    }

    @Published private(set) var labels: [String: String] = [:]
    @Published private(set) var news: [String: News] = [:]
    private var running: [String: Task<News?, Never>] = [:]

    /// Only the titles that lead the page carry a label; each is asked about once.
    func look(_ items: [MediaMatch]) async {
        await withTaskGroup(of: Void.self) { group in
            for m in items where labels[m.id] == nil {
                group.addTask {
                    guard let text = await self.ask(m)?.label else { return }
                    await self.put(text, for: m.id)
                }
            }
        }
    }
    private func put(_ text: String, for id: String) { labels[id] = text }

    @discardableResult
    func ask(_ m: MediaMatch) async -> News? {
        if let n = news[m.id] { return n }
        guard let id = m.tmdb else { return nil }
        if let r = running[m.id] { return await r.value }
        let series = m.type == "series"
        let work = Task { () -> News? in
            guard let f = await Self.find(id, series: series) else { return nil }
            var n = News(label: f.label, line: f.line, backdrop: f.backdrop)
            let place = await TopCharts.shared.place(of: id, movies: !series).flatMap { p in
                Hub.find(p.hub).map { "מקום \(p.place) ב-\(Taste.ltr($0.title))" }
            }
            n.line = [place, f.line].compactMap { $0 }.joined(separator: " · ")
            if n.line?.isEmpty == true { n.line = nil }
            return n
        }
        running[m.id] = work
        let found = await work.value
        running[m.id] = nil
        if let found { news[m.id] = found }
        return found
    }

    private struct Found: Sendable {
        var label: String?, line: String?, backdrop: URL?
    }

    nonisolated private static func date(_ v: Any?) -> Date? {
        guard let s = v as? String else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: s)
    }

    /// "2027-01-06" → "6 בינואר"; a year further than the next one is written too.
    nonisolated static func dateText(_ s: String?) -> String? {
        guard let d = date(s) else { return nil }
        let names = ["ינואר", "פברואר", "מרץ", "אפריל", "מאי", "יוני", "יולי", "אוגוסט", "ספטמבר", "אוקטובר", "נובמבר", "דצמבר"]
        let c = Calendar(identifier: .gregorian), p = c.dateComponents([.year, .month, .day], from: d)
        guard let year = p.year, let month = p.month, let day = p.day else { return nil }
        return "\(day) ב\(names[month - 1])" + (year > c.component(.year, from: Date()) + 1 ? " \(year)" : "")
    }

    /// "מחר", "בעוד יומיים", up to "בעוד שבוע". Further than that, the date.
    nonisolated static func soonText(_ s: String?) -> String? {
        guard let d = date(s) else { return nil }
        let c = Calendar.current
        return near(c.dateComponents([.day], from: c.startOfDay(for: Date()), to: c.startOfDay(for: d)).day ?? 99) ?? dateText(s)
    }
    nonisolated static func near(_ days: Int) -> String? {
        switch days {
        case 0: return "היום"
        case 1: return "מחר"
        case 2: return "בעוד יומיים"
        case 3...6: return "בעוד \(days) ימים"
        case 7: return "בעוד שבוע"
        default: return nil
        }
    }

    /// From TMDB's list of releases: whether it can already be bought or streamed, and if not, from what day.
    /// Here or in America first; other countries only where these say nothing.
    nonisolated static func atHome(_ v: Any?) -> (out: Bool, next: String?, since: String?) {
        let today = String(Hub.since(0, .movie).split(separator: "=").last ?? "")
        var near: [String] = [], far: [String] = []
        for c in (v as? [String: Any])?["results"] as? [[String: Any]] ?? [] {
            let days = (c["release_dates"] as? [[String: Any]] ?? []).filter { [4, 5].contains($0["type"] as? Int ?? 0) }        // digital, or a disc
                .compactMap { ($0["release_date"] as? String).map { String($0.prefix(10)) } }
            if ["IL", "US", "GB"].contains(c["iso_3166_1"] as? String ?? "") { near += days } else { far += days }
        }
        if let d = near.filter({ $0 <= today }).min() { return (true, nil, d) }
        if let n = near.min() { return (false, n, nil) }
        if let d = far.filter({ $0 <= today }).min() { return (true, nil, d) }
        return (false, far.min(), nil)
    }

    /// "פרק חדש ביום רביעי"
    nonisolated private static func coming(_ d: [String: Any], series: Bool) -> String? {
        let c = Calendar(identifier: .gregorian)
        func left(_ v: Any?) -> Int? {
            date(v).flatMap { c.dateComponents([.day], from: c.startOfDay(for: Date()), to: $0).day }
        }
        guard series else {
            // What matters is when it can be seen at home, not in the cinemas.
            let home = atHome(d["release_dates"])
            if home.out { return nil }
            if let text = soonText(home.next) { return "לצפייה בבית " + (text == dateText(home.next) ? "מ-\(text)" : text) }
            guard let age = left(d["release_date"]), age > -120 else { return nil }
            return "בקרוב לצפייה בבית"
        }
        guard let next = d["next_episode_to_air"] as? [String: Any], let n = left(next["air_date"]), n >= 0,
              let day = date(next["air_date"]), let text = dateText(next["air_date"] as? String) else { return nil }
        let season = next["season_number"] as? Int ?? 1, first = next["episode_number"] as? Int == 1
        let what = !first ? "פרק חדש" : season <= 1 ? "סדרה חדשה" : "עונה \(season)"
        switch n {
        case 0: return what + " היום"
        case 1: return what + " מחר"
        case 2..<7: return what + " ביום " + ["ראשון", "שני", "שלישי", "רביעי", "חמישי", "שישי", "שבת"][c.component(.weekday, from: day) - 1]
        default: return n < 120 || first ? what + " ב-" + text : nil
        }
    }

    nonisolated private static func find(_ id: Int, series: Bool) async -> Found? {
        guard let d = await TMDB.get("/\(series ? "tv" : "movie")/\(id)?language=he-IL&append_to_response=release_dates") else { return nil }
        var out = Found()
        out.line = coming(d, series: series)
        out.backdrop = (d["backdrop_path"] as? String).flatMap { URL(string: "https://image.tmdb.org/t/p/w780\($0)") }
        func days(_ v: Any?) -> Double? { date(v).map { Date().timeIntervalSince($0) / 86400 } }
        guard series else {
            // "New" is what can already be watched well at home, counted from that day. What is still only in the cinemas is "soon", as the line under it says.
            if let age = days(d["release_date"]) {
                let home = atHome(d["release_dates"])
                if !home.out && age < 120 { out.label = "בקרוב" } else if home.out, age < 400, let n = days(home.since), n <= 60 { out.label = "חדש" }
            }
            return out
        }
        let aired = (d["seasons"] as? [[String: Any]] ?? []).compactMap { s -> (Int, Double)? in
            guard let n = s["season_number"] as? Int, n > 0, let age = days(s["air_date"]), age >= 0 else { return nil }
            return (n, age)
        }
        if let last = aired.max(by: { $0.0 < $1.0 }), last.1 <= 45 {
            out.label = last.0 == 1 ? "סדרה חדשה" : "עונה חדשה"
        } else if let age = days(d["last_air_date"]), age >= 0, age <= 8 {
            out.label = "פרק חדש"
        }
        return out
    }
}
