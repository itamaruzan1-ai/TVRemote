import Foundation

/// A movie or series from a TMDB list, with what is needed to rank it.
struct Candidate: Identifiable, Hashable {
    var id: String { match.id }
    let match: MediaMatch
    let genres: [Int]
    let language: String
    let rating: Double
    let votes: Int
    var reason: String?

    static func == (a: Candidate, b: Candidate) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    init?(_ d: [String: Any], kind: String? = nil) {
        let k = kind ?? (d["media_type"] as? String) ?? ""
        guard k == "movie" || k == "tv", let tmdb = d["id"] as? Int,
              let title = (d["title"] as? String) ?? (d["name"] as? String),
              let poster = d["poster_path"] as? String,
              (d["adult"] as? Bool) != true else { return nil }
        let date = (d["release_date"] as? String) ?? (d["first_air_date"] as? String) ?? ""
        let year = String(date.prefix(4))
        match = MediaMatch(title: title, year: year.isEmpty ? nil : year, type: k == "tv" ? "series" : "movie",
                           tmdb: tmdb, imdb: nil, poster: URL(string: "https://image.tmdb.org/t/p/w342\(poster)"),
                           overview: d["overview"] as? String)
        genres = d["genre_ids"] as? [Int] ?? []
        language = d["original_language"] as? String ?? ""
        rating = d["vote_average"] as? Double ?? 0
        votes = d["vote_count"] as? Int ?? 0
    }

    /// Rating pulled toward the average when only a few people voted.
    var quality: Double {
        let v = Double(votes)
        return (v * rating + 300 * 6.4) / (v + 300)
    }
}

/// The deeper facts of one title – what it is about and who made it.
struct TitleFacts: Codable {
    var genres: [Int]
    var keywords: [Int]
    var people: [Int]
    var language: String
    var decade: Int
    var runtime: Int
}

enum WatchFilter: String, CaseIterable, Identifiable {
    case all, movie, series, short, comedy, thriller, action, israeli
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: return "הכל"
        case .movie: return "סרט"
        case .series: return "סדרה"
        case .short: return "קצר"
        case .comedy: return "קומדיה"
        case .thriller: return "מתח"
        case .action: return "אקשן"
        case .israeli: return "ישראלי"
        }
    }
    /// Extra lists to pull so that a narrow filter still has plenty to show.
    var queries: [(String, String)] {
        switch self {
        case .all: return []
        case .movie: return [("movie", "sort_by=popularity.desc&vote_count.gte=500&vote_average.gte=6.8")]
        case .series: return [("tv", "sort_by=popularity.desc&vote_count.gte=300&vote_average.gte=7.2")]
        case .short: return [("movie", "with_runtime.gte=60&with_runtime.lte=100&sort_by=popularity.desc&vote_count.gte=500&vote_average.gte=6.5")]
        case .comedy: return [("movie", "with_genres=35&sort_by=popularity.desc&vote_count.gte=500&vote_average.gte=6.5"),
                              ("tv", "with_genres=35&sort_by=popularity.desc&vote_count.gte=200&vote_average.gte=7")]
        case .thriller: return [("movie", "with_genres=53&sort_by=popularity.desc&vote_count.gte=500&vote_average.gte=6.8"),
                                ("tv", "with_genres=80|9648&sort_by=popularity.desc&vote_count.gte=200&vote_average.gte=7.2")]
        case .action: return [("movie", "with_genres=28&sort_by=popularity.desc&vote_count.gte=800&vote_average.gte=6.6"),
                              ("tv", "with_genres=10759&sort_by=popularity.desc&vote_count.gte=300&vote_average.gte=7.2")]
        case .israeli: return [("movie", "with_original_language=he&sort_by=popularity.desc"),
                               ("tv", "with_original_language=he&sort_by=popularity.desc")]
        }
    }
    func allows(_ c: Candidate, facts: TitleFacts?) -> Bool {
        let g = Set(c.genres)
        switch self {
        case .all: return true
        case .movie: return c.match.type == "movie"
        case .series: return c.match.type == "series"
        case .short: return c.match.type == "movie" && (facts.map { $0.runtime > 0 && $0.runtime <= 100 } ?? false)
        case .comedy: return g.contains(35)
        case .thriller: return !g.isDisjoint(with: [53, 80, 9648])
        case .action: return !g.isDisjoint(with: [28, 10759])
        case .israeli: return c.language == "he"
        }
    }
}

/// Learns what you like, on the phone only, and ranks movies and series by it.
@MainActor
final class Taste: ObservableObject {
    static let shared = Taste()

    enum Vote: String, Codable {
        case liked, disliked, seen, want, skip
        var weight: Double {
            switch self {
            case .liked: return 1
            case .want: return 0.45
            case .seen: return 0.1
            case .skip: return -0.2
            case .disliked: return -1
            }
        }
    }

    struct Entry: Codable, Identifiable {
        var id: String { match.id }
        let match: MediaMatch
        var vote: Vote
        var date: Date
    }

    struct Rail: Identifiable {
        let id: String
        let title: String
        let items: [Candidate]
    }

    @Published private(set) var entries: [Entry] = []
    @Published private(set) var deck: [Candidate] = []
    @Published private(set) var rails: [Rail] = []
    @Published private(set) var loadingDeck = false
    @Published private(set) var loadingRails = false
    private var facts: [String: TitleFacts] = [:]
    private var deckRun = 0
    private var railsDate: Date?
    private var railsStamp = 0
    private var stamp = 0                 // grows with every like/dislike

    private let key = "tasteEntries"
    private let factsFile = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("title-facts.json")

    init() {
        if let d = UserDefaults.standard.data(forKey: key), let e = try? JSONDecoder().decode([Entry].self, from: d) { entries = e }
        if let d = try? Data(contentsOf: factsFile), let f = try? JSONDecoder().decode([String: TitleFacts].self, from: d) { facts = f }
    }

    // MARK: votes

    var likedCount: Int { entries.filter { $0.vote == .liked }.count }
    var wantList: [MediaMatch] { entries.filter { $0.vote == .want }.sorted { $0.date > $1.date }.map(\.match) }
    func vote(for m: MediaMatch) -> Vote? { entries.first { $0.id == m.id }?.vote }

    /// nil removes the title from the taste.
    func set(_ vote: Vote?, for m: MediaMatch) {
        entries.removeAll { $0.id == m.id }
        if let vote { entries.append(Entry(match: m, vote: vote, date: Date())) }
        stamp += 1
        if let d = try? JSONEncoder().encode(entries) { UserDefaults.standard.set(d, forKey: key) }
    }

    /// Swiped on the deck: remember it and move on.
    func swipe(_ c: Candidate, _ vote: Vote) {
        set(vote, for: c.match)
        deck.removeAll { $0.id == c.id }
    }

    func undo(_ c: Candidate) {
        set(nil, for: c.match)
        deck.insert(c, at: 0)
    }

    /// Titles that must not be offered again. A left swipe expires after two months.
    private var hidden: Set<String> {
        let old = Date().addingTimeInterval(-60 * 86400)
        return Set(entries.filter { $0.vote != .skip || $0.date > old }.map(\.id) + RecentTitles.shared.items.map(\.id))
    }

    /// Everything that teaches something, strongest and newest first. Titles played from the remote count too.
    private var lessons: [(MediaMatch, Double)] {
        var out = entries.map { e -> (MediaMatch, Double) in
            let age = Date().timeIntervalSince(e.date) / 86400
            return (e.match, e.vote.weight * (0.6 + 0.4 * exp(-age / 180)))
        }
        let known = Set(entries.map(\.id))
        out += RecentTitles.shared.items.filter { !known.contains($0.id) }.map { ($0, 0.35) }
        return out.sorted { abs($0.1) > abs($1.1) }
    }

    // MARK: network

    nonisolated private static func list(_ path: String, kind: String? = nil) async -> [Candidate] {
        let j = await TMDB.get(path + (path.contains("?") ? "&" : "?") + "language=he-IL")
        return (j?["results"] as? [[String: Any]] ?? []).compactMap { Candidate($0, kind: kind) }
    }

    nonisolated static func discover(_ kind: String, _ query: String, page: Int = 1) async -> [Candidate] {
        let q = query.replacingOccurrences(of: "|", with: "%7C")
        return await list("/discover/\(kind)?include_adult=false&page=\(page)&\(q)", kind: kind)
    }

    nonisolated private static func kind(_ m: MediaMatch) -> String { m.type == "series" ? "tv" : "movie" }

    nonisolated private static func fetchFacts(_ m: MediaMatch) async -> TitleFacts? {
        guard let id = m.tmdb,
              let d = await TMDB.get("/\(kind(m))/\(id)?append_to_response=keywords,credits") else { return nil }
        func ids(_ v: Any?) -> [Int] { (v as? [[String: Any]] ?? []).compactMap { $0["id"] as? Int } }
        let k = d["keywords"] as? [String: Any]
        let credits = d["credits"] as? [String: Any]
        let directors = (credits?["crew"] as? [[String: Any]] ?? []).filter { ($0["job"] as? String) == "Director" }
        let date = (d["release_date"] as? String) ?? (d["first_air_date"] as? String) ?? ""
        return TitleFacts(genres: ids(d["genres"]),
                          keywords: Array(ids(k?["keywords"] ?? k?["results"]).prefix(25)),
                          people: ids(d["created_by"]) + ids(directors) + Array(ids(credits?["cast"]).prefix(6)),
                          language: d["original_language"] as? String ?? "",
                          decade: (Int(date.prefix(4)) ?? 0) / 10,
                          runtime: d["runtime"] as? Int ?? 0)
    }

    private func learnFacts(_ titles: [MediaMatch]) async {
        let missing = titles.filter { facts[$0.id] == nil && $0.tmdb != nil }
        for start in stride(from: 0, to: missing.count, by: 8) {
            let part = missing[start..<min(start + 8, missing.count)]
            await withTaskGroup(of: (String, TitleFacts?).self) { group in
                for m in part { group.addTask { (m.id, await Self.fetchFacts(m)) } }
                for await (id, f) in group { if let f { facts[id] = f } }
            }
        }
        guard !missing.isEmpty else { return }
        if facts.count > 3000 { facts = [:] }
        if let d = try? JSONEncoder().encode(facts) { try? d.write(to: factsFile) }
    }

    // MARK: profile

    /// How much each genre, theme, person, language and decade is liked, about -1...1.
    private struct Profile {
        var genres: [Int: Double] = [:]
        var keywords: [Int: Double] = [:]
        var people: [Int: Double] = [:]
        var languages: [String: Double] = [:]
        var decades: [Int: Double] = [:]

        static func scaled<K>(_ d: [K: Double]) -> [K: Double] {
            let top = d.values.map(abs).max() ?? 0
            return top > 0 ? d.mapValues { $0 / top } : d
        }
        static func match(_ ids: [Int], _ w: [Int: Double]) -> Double {
            guard !ids.isEmpty else { return 0 }
            let sum = ids.reduce(0.0) { $0 + (w[$1] ?? 0) }
            return sum / Double(ids.count).squareRoot()
        }
    }

    private func profile() -> Profile {
        var p = Profile()
        for (m, w) in lessons {
            guard let f = facts[m.id] else { continue }
            let g = w / Double(max(1, f.genres.count)).squareRoot()
            for x in f.genres { p.genres[x, default: 0] += g }
            let k = w / Double(max(1, f.keywords.count)).squareRoot()
            for x in f.keywords { p.keywords[x, default: 0] += k }
            for x in f.people { p.people[x, default: 0] += w }
            p.languages[f.language, default: 0] += w
            p.decades[f.decade, default: 0] += w
        }
        p.genres = Profile.scaled(p.genres)
        p.keywords = Profile.scaled(p.keywords)
        p.people = Profile.scaled(p.people)
        p.languages = Profile.scaled(p.languages)
        p.decades = Profile.scaled(p.decades)
        return p
    }

    // MARK: ranking

    private struct Pool {
        var items: [String: Candidate] = [:]
        var links: [String: Double] = [:]          // how strongly liked titles point to it
        var why: [String: (String, Double)] = [:]  // the title that points to it most
        mutating func add(_ list: [Candidate]) { for c in list where items[c.id] == nil { items[c.id] = c } }
    }

    /// 1. "People who liked X also liked" for your titles, plus lists by your genres and themes.
    /// 2. A quick score picks the best 70, 3. their themes and people are compared to your profile,
    /// 4. the order is mixed so that similar titles don't come one after the other.
    private func rank(_ filter: WatchFilter) async -> [Candidate] {
        let learned = lessons
        await learnFacts(learned.prefix(60).map(\.0))
        let p = profile()
        var pool = Pool()

        let seeds = learned.filter { $0.1 > 0.2 && $0.0.tmdb != nil }.prefix(14)
        await withTaskGroup(of: (MediaMatch, Double, [Candidate]).self) { group in
            for (m, w) in seeds {
                group.addTask {
                    let k = Self.kind(m)
                    return (m, w, await Self.list("/\(k)/\(m.tmdb ?? 0)/recommendations", kind: k))
                }
            }
            for await (m, w, list) in group {
                pool.add(list)
                for (i, c) in list.enumerated() {
                    let s = w * (1 - Double(i) / 30)
                    pool.links[c.id, default: 0] += s
                    if s > (pool.why[c.id]?.1 ?? 0) { pool.why[c.id] = (m.title, s) }
                }
            }
        }

        var queries = filter.queries
        let topGenres = p.genres.filter { $0.value > 0.3 }.sorted { $0.value > $1.value }.prefix(2).map(\.key)
        let topThemes = p.keywords.filter { $0.value > 0.35 }.sorted { $0.value > $1.value }.prefix(6).map(\.key)
        if !topGenres.isEmpty {
            let g = topGenres.map(String.init).joined(separator: ",")
            queries.append(("movie", "with_genres=\(g)&sort_by=vote_average.desc&vote_count.gte=1500"))
            queries.append(("tv", "with_genres=\(g)&sort_by=vote_average.desc&vote_count.gte=500"))
        }
        if !topThemes.isEmpty {
            let k = topThemes.map(String.init).joined(separator: "|")
            queries.append(("movie", "with_keywords=\(k)&sort_by=popularity.desc&vote_count.gte=400&vote_average.gte=6.5"))
            queries.append(("tv", "with_keywords=\(k)&sort_by=popularity.desc&vote_count.gte=150&vote_average.gte=7"))
        }
        await withTaskGroup(of: [Candidate].self) { group in
            for (k, q) in queries {
                group.addTask { await Self.discover(k, q) }
                if filter != .all { group.addTask { await Self.discover(k, q, page: 2) } }
            }
            group.addTask { await Self.list("/trending/all/week") }
            for await list in group { pool.add(list) }
        }

        let skip = hidden
        let strongest = max(0.001, pool.links.values.max() ?? 0)
        func quick(_ c: Candidate) -> Double {
            let link = ((pool.links[c.id] ?? 0) / strongest).squareRoot()
            return 1.5 * link + 0.8 * Profile.match(c.genres, p.genres) + 0.5 * (c.quality - 6.4)
        }
        let open = pool.items.values.filter { !skip.contains($0.id) && (filter == .short ? $0.match.type == "movie" : filter.allows($0, facts: nil)) }
        let first = open.map { ($0, quick($0)) }.sorted { $0.1 > $1.1 }.prefix(70)
        await learnFacts(first.map(\.0.match))

        var scored: [(Candidate, Double)] = []
        for (c, base) in first {
            let f = facts[c.id]
            guard filter.allows(c, facts: f) else { continue }
            var s = base
            if let f {
                s += 1.1 * Profile.match(f.keywords, p.keywords)
                s += 0.7 * Profile.match(f.people, p.people)
                s += 0.35 * (p.languages[f.language] ?? 0)
                s += 0.25 * (p.decades[f.decade] ?? 0)
            }
            var item = c
            item.reason = pool.why[c.id].map { "כי אהבת את \($0.0)" }
            scored.append((item, s))
        }

        // Mix: each pick loses a little for every genre it shares with the last few.
        var out: [Candidate] = []
        while !scored.isEmpty && out.count < 50 {
            let last = out.suffix(3)
            var best = 0
            var bestScore = -Double.infinity
            for (i, (c, s)) in scored.enumerated() {
                var v = s
                for o in last {
                    let shared = Set(o.genres).intersection(c.genres).count
                    v -= 0.18 * Double(shared)
                    if o.reason != nil && o.reason == c.reason { v -= 0.3 }
                }
                if v > bestScore { bestScore = v; best = i }
            }
            out.append(scored.remove(at: best).0)
        }
        return out
    }

    func loadDeck(_ filter: WatchFilter) async {
        deckRun += 1
        let run = deckRun
        loadingDeck = true
        let r = await rank(filter)
        guard run == deckRun else { return }
        deck = r
        loadingDeck = false
    }

    // MARK: discovery

    func loadRails(force: Bool = false) async {
        if !force, !rails.isEmpty, stamp == railsStamp, let d = railsDate, Date().timeIntervalSince(d) < 6 * 3600 { return }
        guard !loadingRails else { return }
        loadingRails = true
        defer { loadingRails = false }
        let now = stamp
        let skip = hidden
        var out: [Rail] = []
        func add(_ id: String, _ title: String, _ items: [Candidate]) {
            let left = items.filter { !skip.contains($0.id) }
            if left.count >= 4 { out.append(Rail(id: id, title: title, items: left)) }
        }
        if likedCount > 0 { add("you", "בשבילך", await rank(.all)) }
        async let trending = Self.list("/trending/all/week")
        async let israeliTV = Self.discover("tv", "with_original_language=he&sort_by=popularity.desc")
        async let israeliMovies = Self.discover("movie", "with_original_language=he&sort_by=popularity.desc")
        async let gems = Self.discover("movie", "sort_by=vote_average.desc&vote_count.gte=300&vote_count.lte=1500&vote_average.gte=7.6")
        async let series = Self.discover("tv", "sort_by=popularity.desc&vote_count.gte=500&vote_average.gte=8")
        for (m, _) in lessons.filter({ $0.1 > 0.8 && $0.0.tmdb != nil }).shuffled().prefix(2) {
            let k = Self.kind(m)
            add("like" + m.id, "כי אהבת את \(m.title)", await Self.list("/\(k)/\(m.tmdb ?? 0)/recommendations", kind: k))
        }
        add("trend", "חם השבוע", await trending)
        add("heTV", "סדרות ישראליות", await israeliTV)
        add("heMovie", "סרטים ישראליים", await israeliMovies)
        add("tv", "סדרות שאסור לפספס", await series)
        add("gems", "פנינים נסתרות", await gems)
        let names: [(Int, String)] = [(35, "קומדיה"), (28, "אקשן"), (53, "מתח"), (18, "דרמה"), (878, "מדע בדיוני"),
                                      (16, "אנימציה"), (27, "אימה"), (80, "פשע"), (12, "הרפתקאות"), (10749, "רומנטי")]
        let p = profile()
        let order = names.sorted { (p.genres[$0.0] ?? 0) > (p.genres[$1.0] ?? 0) }.prefix(5)
        for (g, name) in order {
            add("g\(g)", name, await Self.discover("movie", "with_genres=\(g)&sort_by=popularity.desc&vote_count.gte=1000&vote_average.gte=6.5"))
        }
        if !out.isEmpty {
            rails = out
            railsDate = Date()
            railsStamp = now
        }
    }

    /// Endless "more" list under the rails.
    func more(page: Int) async -> [Candidate] {
        async let a = Self.discover("movie", "sort_by=popularity.desc&vote_count.gte=700&vote_average.gte=6.3", page: page)
        async let b = Self.discover("tv", "sort_by=popularity.desc&vote_count.gte=300&vote_average.gte=7", page: page)
        let (x, y) = await (a, b)
        let skip = hidden
        let p = profile()
        return (x + y).filter { !skip.contains($0.id) }
            .sorted { Profile.match($0.genres, p.genres) + 0.3 * $0.quality > Profile.match($1.genres, p.genres) + 0.3 * $1.quality }
    }

    /// Well-known titles for the first "what did you like" page.
    func famous() async -> [MediaMatch] {
        async let a = Self.discover("movie", "sort_by=vote_count.desc")
        async let b = Self.discover("tv", "sort_by=vote_count.desc")
        async let c = Self.discover("movie", "sort_by=vote_count.desc&primary_release_date.gte=2018-01-01")
        async let d = Self.discover("tv", "sort_by=popularity.desc&with_original_language=he")
        async let e = Self.discover("movie", "sort_by=vote_count.desc&with_genres=35")
        let lists = await [a, b, c, d, e]
        var out: [MediaMatch] = []
        var used = Set<String>()
        for i in 0..<20 {
            for l in lists where i < l.count && used.insert(l[i].id).inserted { out.append(l[i].match) }
        }
        return out
    }
}
