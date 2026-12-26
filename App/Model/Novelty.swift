import Foundation

/// The small label on a poster: a new season, a new episode, a new title.
@MainActor
final class Novelty: ObservableObject {
    static let shared = Novelty()
    @Published private(set) var labels: [String: String] = [:]
    private var asked = Set<String>()

    /// Only the titles that lead the page are asked about; each one once.
    func look(_ items: [MediaMatch]) async {
        let new = items.filter { $0.tmdb != nil && asked.insert($0.id).inserted }
        guard !new.isEmpty else { return }
        var found: [String: String] = [:]
        await withTaskGroup(of: (String, String?).self) { group in
            for m in new {
                let id = m.tmdb ?? 0, series = m.type == "series", key = m.id
                group.addTask { (key, await Self.label(id, series: series)) }
            }
            for await (key, label) in group { found[key] = label }
        }
        labels.merge(found) { $1 }
    }

    nonisolated private static func label(_ id: Int, series: Bool) async -> String? {
        guard let d = await TMDB.get("/\(series ? "tv" : "movie")/\(id)?language=he-IL") else { return nil }
        func days(_ v: Any?) -> Double? {
            guard let s = v as? String else { return nil }
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd"
            return f.date(from: s).map { Date().timeIntervalSince($0) / 86400 }
        }
        guard series else {
            guard let age = days(d["release_date"]) else { return nil }
            return age < 0 ? "בקרוב" : age <= 60 ? "חדש" : nil
        }
        let aired = (d["seasons"] as? [[String: Any]] ?? []).compactMap { s -> (Int, Double)? in
            guard let n = s["season_number"] as? Int, n > 0, let age = days(s["air_date"]), age >= 0 else { return nil }
            return (n, age)
        }
        if let last = aired.max(by: { $0.0 < $1.0 }), last.1 <= 45 { return last.0 == 1 ? "סדרה חדשה" : "עונה חדשה" }
        if let age = days(d["last_air_date"]), age >= 0, age <= 8 { return "פרק חדש" }
        return nil
    }
}
