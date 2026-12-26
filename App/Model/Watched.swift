import Foundation

/// What was really watched on the TV and for how long. The remote checks what plays anyway;
/// this only adds up the minutes, on the phone.
@MainActor
final class Watched {
    static let shared = Watched()

    struct Entry: Codable {
        let match: MediaMatch
        var minutes: Double
        var last: Date
        var episodes: [String]          // of a series, "2:5"

        /// Finishing a movie, or coming back for another episode, says "liked".
        var weight: Double {
            if match.type == "series" {
                return episodes.count >= 4 ? 1 : episodes.count >= 2 ? 0.8 : minutes >= 15 ? 0.45 : minutes >= 5 ? 0.1 : 0
            }
            return minutes >= 60 ? 0.85 : minutes >= 25 ? 0.5 : minutes >= 8 ? 0.1 : 0
        }
    }

    private(set) var entries: [String: Entry] = [:]
    private(set) var changes = 0                // grows when a weight changes
    private var lastTick: Date?
    private var unsaved = 0.0
    private let key = "watchedLog"

    init() {
        if let d = UserDefaults.standard.data(forKey: key), let e = try? JSONDecoder().decode([String: Entry].self, from: d) { entries = e }
    }

    /// Called with every look at the TV (four times a minute).
    func tick(_ item: NowPlayingItem?, playing: Bool) {
        let now = Date()
        defer { lastTick = now }
        guard playing, let item, let id = item.tmdbID, let before = lastTick else { return }
        let passed = now.timeIntervalSince(before)
        guard passed > 0, passed < 60 else { return }
        let year = item.isTV ? nil : item.subtitle.flatMap { $0.count == 4 && Int($0) != nil ? $0 : nil }
        let m = MediaMatch(title: item.title, year: year, type: item.isTV ? "series" : "movie", tmdb: id, imdb: nil,
                           poster: item.posterURL, overview: nil)
        var e = entries[m.id] ?? Entry(match: m, minutes: 0, last: now, episodes: [])
        let old = e.weight
        e.minutes += passed / 60
        e.last = now
        if let s = item.season, let n = item.episode, !e.episodes.contains("\(s):\(n)") {
            e.episodes = (e.episodes + ["\(s):\(n)"]).suffix(30)
        }
        entries[m.id] = e
        if e.weight != old { changes += 1 }
        unsaved += passed
        if unsaved > 60 || e.weight != old { save() }
    }

    private func save() {
        unsaved = 0
        if entries.count > 300 {
            for (k, _) in entries.sorted(by: { $0.value.last < $1.value.last }).prefix(entries.count - 300) { entries[k] = nil }
        }
        if let d = try? JSONEncoder().encode(entries) { UserDefaults.standard.set(d, forKey: key) }
    }
}
