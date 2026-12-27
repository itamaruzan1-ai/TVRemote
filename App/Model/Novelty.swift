import Foundation

/// What is new about the titles on the page. `labels` stand at the foot of the leading posters: a new season, a new episode, a new title.
@MainActor
final class Novelty: ObservableObject {
    static let shared = Novelty()

    struct News: Sendable {
        var label: String?          // "עונה חדשה"
        var line: String?           // "מקום 1 ב-Apple TV · פרק חדש ביום רביעי"
        var mark: URL?              // the icon of the service that has it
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
            n.mark = await Taste.shared.mark(f.offers, series ? .series : .movie)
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
        var offers: [Offer] = []
    }
    struct Offer: Sendable { let id: Int; let name: String }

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

    /// "פרק חדש ביום רביעי"
    nonisolated private static func coming(_ d: [String: Any], series: Bool) -> String? {
        let c = Calendar(identifier: .gregorian)
        func left(_ v: Any?) -> Int? {
            date(v).flatMap { c.dateComponents([.day], from: c.startOfDay(for: Date()), to: $0).day }
        }
        guard series else {
            guard let n = left(d["release_date"]), n > 0, let text = dateText(d["release_date"] as? String) else { return nil }
            return "יוצא ב-\(text)"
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
        guard let d = await TMDB.get("/\(series ? "tv" : "movie")/\(id)?language=he-IL&append_to_response=watch/providers") else { return nil }
        var out = Found()
        out.line = coming(d, series: series)
        out.backdrop = (d["backdrop_path"] as? String).flatMap { URL(string: "https://image.tmdb.org/t/p/w780\($0)") }
        let here = ((d["watch/providers"] as? [String: Any])?["results"] as? [String: Any])?["US"] as? [String: Any]
        out.offers = (here?["flatrate"] as? [[String: Any]] ?? []).compactMap { p in
            (p["provider_id"] as? Int).map { Offer(id: $0, name: (p["provider_name"] as? String ?? "").lowercased()) }
        }
        func days(_ v: Any?) -> Double? { date(v).map { Date().timeIntervalSince($0) / 86400 } }
        guard series else {
            if let age = days(d["release_date"]) { out.label = age < 0 ? "בקרוב" : age <= 60 ? "חדש" : nil }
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
