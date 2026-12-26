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

        /// How much of the movie ("m") or of each episode ("2:5") was really watched, 0 to 1.
        var parts: [String: Double]?

        static let enough = 0.6             // of a movie or an episode: only then it was really liked

        /// Entries from before the parts were kept: a guess from the minutes.
        var seen: [String: Double] {
            if let parts { return parts }
            if match.type != "series" { return ["m": min(1, minutes / 100)] }
            return Dictionary(episodes.prefix(Int(minutes / 25)).map { ($0, 1) }) { a, _ in a }
        }
        var finished: Int { seen.values.filter { $0 >= Self.enough }.count }

        /// Trying something for a few minutes teaches nothing. Most of a movie or an episode does, and more episodes more.
        var weight: Double {
            let n = finished
            if match.type == "series" { return n >= 4 ? 1 : n >= 2 ? 0.85 : n == 1 ? 0.6 : 0 }
            return n > 0 ? 0.9 : 0
        }
    }

    private(set) var entries: [String: Entry] = [:]
    private(set) var changes = 0                // grows when a weight changes
    private var lastTick: Date?
    private var lastPart: (id: String, position: Double)?
    private var here: (id: String, seconds: Double) = ("", 0)     // watched in a row, of the part on now
    private var unsaved = 0.0
    private let key = "watchedLog"

    init() {
        if let d = UserDefaults.standard.data(forKey: key), let e = try? JSONDecoder().decode([String: Entry].self, from: d) { entries = e }
    }

    /// Called with every look at the TV (four times a minute).
    func tick(_ item: NowPlayingItem?, playing: Bool, playback: PlaybackPosition?) {
        let now = Date()
        let part = item.map { i in i.season.flatMap { s in i.episode.map { "\(s):\($0)" } } ?? "m" } ?? ""
        let place = "\(item?.tmdbID ?? 0)|\(part)"
        let before = lastTick, was = lastPart
        lastTick = now
        lastPart = playback.map { (place, $0.current) }
        guard playing, let item, let id = item.tmdbID, let before else { return }
        var passed = now.timeIntervalSince(before)
        if passed >= 60 {
            // The phone slept meanwhile: what the TV moved on by since then, and no more than the time that went by.
            guard let was, was.id == place, let at = playback?.current, at > was.position else { return }
            passed = min(passed, at - was.position)
        }
        guard passed > 0 else { return }
        if here.id != place { here = (place, 0) }
        here.seconds += passed
        let known = playback.map(\.duration).flatMap { $0 > 300 ? $0 : nil }
        let length = known ?? Double(item.runtime.flatMap { $0 > 5 ? $0 : nil } ?? (item.isTV ? 45 : 100)) * 60
        let year = item.isTV ? nil : item.subtitle.flatMap { $0.count == 4 && Int($0) != nil ? $0 : nil }
        let m = MediaMatch(title: item.title, year: year, type: item.isTV ? "series" : "movie", tmdb: id, imdb: nil,
                           poster: item.posterURL, overview: nil)
        var e = entries[m.id] ?? Entry(match: m, minutes: 0, last: now, episodes: [], parts: [:])
        let old = e.weight
        var seen = e.seen
        var share = min(1, (seen[part] ?? 0) + passed / length)
        // Joined late, already past the mark and still watching: the rest was seen while the phone was away.
        if known != nil, let at = playback?.current, at / length >= Entry.enough, here.seconds >= 300 { share = max(share, at / length) }
        if !item.isTV || part != "m" { seen[part] = share }
        e.parts = seen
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
