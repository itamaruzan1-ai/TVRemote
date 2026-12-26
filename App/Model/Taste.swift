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

/// Movies and series are never mixed.
enum WatchKind: String, CaseIterable, Identifiable {
    case movie, series
    var id: String { rawValue }
    var tmdb: String { self == .movie ? "movie" : "tv" }
    var title: String { self == .movie ? "סרטים" : "סדרות" }
}

/// TMDB has separate genre ids for series ("Action & Adventure"); compare them as movie genres.
enum Genre {
    static func common(_ ids: [Int]) -> [Int] {
        ids.flatMap { id -> [Int] in
            switch id {
            case 10759: return [28, 12]
            case 10765: return [878, 14]
            case 10768: return [10752]
            case 10762: return [10751]
            default: return [id]
            }
        }
    }
    static func forSeries(_ id: Int) -> Int? {
        switch id {
        case 28, 12: return 10759
        case 878, 14: return 10765
        case 10752: return 10768
        case 53: return 9648
        case 27, 10749, 36, 10402, 10770: return nil    // series have no such genre
        default: return id
        }
    }
}

enum WatchFilter: String, CaseIterable, Identifiable {
    case all, israeli, comedy, horror, action, thriller, crime, romance, scifi, animation, anime
    case family, drama, adventure, war, documentary, fresh, classic, short
    var id: String { rawValue }

    private var info: (String, String) {
        switch self {
        case .all: return ("✨", "הכל")
        case .israeli: return ("🇮🇱", "ישראלי")
        case .comedy: return ("😂", "קומדיה")
        case .horror: return ("👻", "אימה")
        case .action: return ("💥", "אקשן")
        case .thriller: return ("😱", "מתח")
        case .crime: return ("🕵️", "פשע")
        case .romance: return ("❤️", "רומנטי")
        case .scifi: return ("🚀", "מדע בדיוני")
        case .animation: return ("🎨", "אנימציה")
        case .anime: return ("🍥", "אנימה")
        case .family: return ("👨‍👩‍👧", "משפחה")
        case .drama: return ("🎭", "דרמה")
        case .adventure: return ("🗺️", "הרפתקאות")
        case .war: return ("🪖", "מלחמה")
        case .documentary: return ("🎥", "דוקו")
        case .fresh: return ("🔥", "חדשים")
        case .classic: return ("📼", "קלאסיקות")
        case .short: return ("⏱️", "קצרים")
        }
    }
    var emoji: String { info.0 }
    var title: String { info.1 }

    /// TMDB genre ids that belong here (movies and series use different ones).
    private var genres: Set<Int> {
        switch self {
        case .comedy: return [35]
        case .horror: return [27]
        case .action: return [28, 10759]
        case .thriller: return [53, 9648]
        case .crime: return [80]
        case .romance: return [10749]
        case .scifi: return [878, 10765]
        case .animation: return [16]
        case .family: return [10751, 10762]
        case .drama: return [18]
        case .adventure: return [12]
        case .war: return [10752, 10768]
        case .documentary: return [99]
        default: return []
        }
    }

    /// The lists that fill this category.
    var queries: [(String, String)] {
        let film = "&sort_by=popularity.desc&vote_count.gte=400&vote_average.gte=6.3"
        let show = "&sort_by=popularity.desc&vote_count.gte=120&vote_average.gte=6.8"
        func both(_ m: Int, _ t: Int) -> [(String, String)] {
            [("movie", "with_genres=\(m)" + film), ("tv", "with_genres=\(t)" + show)]
        }
        switch self {
        case .all: return [("movie", "with_runtime.gte=60" + film), ("tv", "include_null_first_air_dates=false" + show)]
        case .israeli: return [("tv", "with_original_language=he&sort_by=popularity.desc"),
                               ("movie", "with_original_language=he&sort_by=popularity.desc")]
        case .comedy: return both(35, 35)
        case .horror: return [("movie", "with_genres=27&sort_by=popularity.desc&vote_count.gte=300&vote_average.gte=6"),
                              ("tv", "with_keywords=315058" + show)]
        case .action: return both(28, 10759)
        case .thriller: return both(53, 9648)
        case .crime: return both(80, 80)
        case .romance: return [("movie", "with_genres=10749" + film), ("tv", "with_keywords=9840" + show)]
        case .scifi: return both(878, 10765)
        case .animation: return both(16, 16)
        case .anime: return [("tv", "with_keywords=210024" + show), ("movie", "with_keywords=210024" + film)]
        case .family: return both(10751, 10751)
        case .drama: return both(18, 18)
        case .adventure: return both(12, 10759)
        case .war: return both(10752, 10768)
        case .documentary: return [("movie", "with_genres=99&sort_by=popularity.desc&vote_count.gte=60&vote_average.gte=6.8"),
                                   ("tv", "with_genres=99&sort_by=popularity.desc&vote_count.gte=30&vote_average.gte=7")]
        case .fresh:
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd"
            let from = f.string(from: Date().addingTimeInterval(-300 * 86400))
            return [("movie", "primary_release_date.gte=\(from)&sort_by=popularity.desc&vote_count.gte=80&vote_average.gte=6"),
                    ("tv", "first_air_date.gte=\(from)&sort_by=popularity.desc&vote_count.gte=30&vote_average.gte=6.5")]
        case .classic: return [("movie", "primary_release_date.lte=1999-12-31&sort_by=vote_count.desc&vote_average.gte=7"),
                               ("tv", "first_air_date.lte=2004-12-31&sort_by=vote_count.desc&vote_average.gte=7.5")]
        case .short: return [("movie", "with_runtime.gte=60&with_runtime.lte=98&sort_by=popularity.desc&vote_count.gte=400&vote_average.gte=6.4"),
                             ("tv", "with_runtime.gte=10&with_runtime.lte=32" + show)]
        }
    }

    /// Your own order and choice of categories.
    static func arranged(order: String, hidden: String) -> [WatchFilter] {
        let saved = order.split(separator: ",").compactMap { WatchFilter(rawValue: String($0)) }
        let off = Set(hidden.split(separator: ",").map(String.init))
        return (saved + allCases.filter { !saved.contains($0) }).filter { $0 == .all || !off.contains($0.rawValue) }
    }

    /// Does a title that came from elsewhere (say, "liked X") belong here?
    func allows(_ c: Candidate) -> Bool {
        switch self {
        case .all: return true
        case .israeli: return c.language == "he"
        case .classic: return (c.match.year.flatMap(Int.init) ?? 9999) < 2000
        case .fresh, .short, .anime: return false       // only their own lists
        default: return !genres.isDisjoint(with: c.genres)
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
    private var facts: [String: TitleFacts] = [:]
    private var deckRun = 0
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

    // MARK: shelves

    struct Shelf: Identifiable {
        var id: String { title }
        let title: String
        let items: [MediaMatch]
    }

    /// The liked titles by genre, each title once. The largest shelf is filled first; small leftovers go together.
    func likedShelves(_ kind: WatchKind) -> [Shelf] {
        let names: [Int: String] = [35: "קומדיה", 28: "אקשן", 53: "מתח", 18: "דרמה", 878: "מדע בדיוני", 16: "אנימציה", 27: "אימה",
                                    80: "פשע", 12: "הרפתקאות", 10749: "רומנטי", 14: "פנטזיה", 10751: "משפחה", 9648: "מסתורין",
                                    36: "היסטוריה", 10752: "מלחמה", 99: "דוקומנטרי", 10402: "מוזיקה", 37: "מערבון", 10764: "ריאליטי"]
        var left = entries.filter { $0.vote == .liked && $0.match.type == kind.rawValue }.sorted { $0.date > $1.date }.map(\.match)
        func genres(_ m: MediaMatch) -> Set<Int> { Set(Genre.common(facts[m.id]?.genres ?? [])) }
        var out: [Shelf] = []
        while true {
            var count: [Int: Double] = [:]
            // Almost everything is also a drama, so it is the last to claim a title.
            for m in left { for g in genres(m) where names[g] != nil { count[g, default: 0] += g == 18 ? 0.5 : 1 } }
            guard let (g, _) = count.max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) else { break }
            let mine = left.filter { genres($0).contains(g) }
            guard mine.count >= 3 else { break }
            out.append(Shelf(title: names[g] ?? "", items: mine))
            left.removeAll { m in mine.contains { $0.id == m.id } }
        }
        if !left.isEmpty { out.append(Shelf(title: out.isEmpty ? "אהבתי" : "עוד שאהבתי", items: left)) }
        return out
    }

    /// Genres of titles that were never looked up.
    func prepareShelves() async {
        await learnFacts(entries.filter { $0.vote == .liked }.map(\.match))
        objectWillChange.send()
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
            let common = Genre.common(f.genres)
            let g = w / Double(max(1, common.count)).squareRoot()
            for x in common { p.genres[x, default: 0] += g }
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
    /// `early` gets a first version after the quick score, so there is something to see right away.
    private func rank(_ filter: WatchFilter, _ kind: WatchKind, early: (([Candidate]) -> Void)? = nil) async -> [Candidate] {
        let learned = lessons
        await learnFacts(learned.prefix(60).map(\.0))
        let p = profile()
        var pool = Pool()

        let seeds = learned.filter { $0.1 > 0.2 && $0.0.tmdb != nil && $0.0.type == kind.rawValue }.prefix(14)
        await withTaskGroup(of: (MediaMatch, Double, [Candidate]).self) { group in
            for (m, w) in seeds {
                group.addTask {
                    let k = Self.kind(m)
                    guard k == kind.tmdb else { return (m, w, []) }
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

        // The category's own lists; everything in them belongs to it.
        var own = Set<String>()
        await withTaskGroup(of: [Candidate].self) { group in
            for (k, q) in filter.queries where k == kind.tmdb {
                for page in 1...2 { group.addTask { await Self.discover(k, q, page: page) } }
            }
            for await list in group {
                pool.add(list)
                own.formUnion(list.map(\.id))
            }
        }

        var queries: [(String, String)] = []
        let topGenres = p.genres.filter { $0.value > 0.3 }.sorted { $0.value > $1.value }.prefix(2).map(\.key)
        let topThemes = p.keywords.filter { $0.value > 0.35 }.sorted { $0.value > $1.value }.prefix(6).map(\.key)
        if !topGenres.isEmpty {
            let tvGenres = Array(Set(topGenres.compactMap(Genre.forSeries)))
            let g = (kind == .movie ? topGenres : tvGenres).map(String.init).joined(separator: ",")
            queries.append(("movie", "with_genres=\(g)&sort_by=vote_average.desc&vote_count.gte=1500"))
            queries.append(("tv", "with_genres=\(g)&sort_by=vote_average.desc&vote_count.gte=500"))
        }
        if !topThemes.isEmpty {
            let k = topThemes.map(String.init).joined(separator: "|")
            queries.append(("movie", "with_keywords=\(k)&sort_by=popularity.desc&vote_count.gte=400&vote_average.gte=6.5"))
            queries.append(("tv", "with_keywords=\(k)&sort_by=popularity.desc&vote_count.gte=150&vote_average.gte=7"))
        }
        await withTaskGroup(of: [Candidate].self) { group in
            for (k, q) in queries where k == kind.tmdb {
                group.addTask { await Self.discover(k, q) }
            }
            group.addTask { await Self.list("/trending/\(kind.tmdb)/week", kind: kind.tmdb) }
            for await list in group { pool.add(list) }
        }

        let skip = hidden
        let strongest = max(0.001, pool.links.values.max() ?? 0)
        func quick(_ c: Candidate) -> Double {
            let link = ((pool.links[c.id] ?? 0) / strongest).squareRoot()
            return 1.5 * link + 0.8 * Profile.match(Genre.common(c.genres), p.genres) + 0.5 * (c.quality - 6.4)
        }
        let open = pool.items.values.filter { $0.match.type == kind.rawValue && !skip.contains($0.id) && (own.contains($0.id) || filter.allows($0)) }
        let first = open.map { ($0, quick($0)) }.sorted { $0.1 > $1.1 }.prefix(70)
        func withReason(_ c: Candidate) -> Candidate {
            var item = c
            item.reason = pool.why[c.id].map { "כי אהבת את \($0.0)" }
            return item
        }
        early?(first.prefix(12).map { withReason($0.0) })
        await learnFacts(first.map(\.0.match))

        var scored: [(Candidate, Double)] = []
        for (c, base) in first {
            var s = base
            if let f = facts[c.id] {
                s += 1.1 * Profile.match(f.keywords, p.keywords)
                s += 0.7 * Profile.match(f.people, p.people)
                s += 0.35 * (p.languages[f.language] ?? 0)
                s += 0.25 * (p.decades[f.decade] ?? 0)
            }
            scored.append((withReason(c), s))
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

    private var deckKey: String?
    private var kept: [String: [Candidate]] = [:]

    func loadDeck(_ filter: WatchFilter, _ kind: WatchKind) async {
        let key = kind.rawValue + filter.rawValue
        deckRun += 1
        let run = deckRun
        if key != deckKey {
            // Another category: its cards replace the old ones at once.
            if let old = deckKey { kept[old] = deck }
            deckKey = key
            let skip = hidden
            deck = (kept[key] ?? []).filter { !skip.contains($0.id) }
            if deck.count >= 6 { loadingDeck = false; return }
        }
        loadingDeck = true
        let full = await rank(filter, kind) { early in
            if run == self.deckRun && self.deck.isEmpty { self.deck = early }
        }
        guard run == deckRun else { return }
        // Keep the cards already in sight; the better order comes after them.
        let front = Array(deck.prefix(3))
        let used = Set(front.map(\.id))
        let skip = hidden
        deck = front + full.filter { !used.contains($0.id) && !skip.contains($0.id) }
        loadingDeck = false
    }

    func removeFromDeck(_ id: String) { deck.removeAll { $0.id == id } }

    // MARK: discovery

    private var railsKept: [WatchKind: (date: Date, stamp: Int, rails: [Rail])] = [:]
    private var railsRun = 0

    func loadRails(_ kind: WatchKind) async {
        railsRun += 1
        let run = railsRun
        if let k = railsKept[kind] {
            rails = k.rails
            if k.stamp == stamp, Date().timeIntervalSince(k.date) < 6 * 3600 { return }
        } else {
            rails = []
        }
        let now = stamp
        let skip = hidden
        let k = kind.tmdb
        var out: [Rail] = []
        func add(_ id: String, _ title: String, _ items: [Candidate]) {
            let left = items.filter { !skip.contains($0.id) }
            if left.count >= 4 { out.append(Rail(id: kind.rawValue + id, title: title, items: left)) }
        }
        let gemsQuery = kind == .movie
            ? "sort_by=vote_average.desc&vote_count.gte=300&vote_count.lte=1500&vote_average.gte=7.6"
            : "sort_by=vote_average.desc&vote_count.gte=120&vote_count.lte=600&vote_average.gte=8"
        async let trending = Self.list("/trending/\(k)/week", kind: k)
        async let israeli = Self.discover(k, "with_original_language=he&sort_by=popularity.desc")
        async let gems = Self.discover(k, gemsQuery)
        async let fresh = category(.fresh, kind, page: 1)
        async let best = Self.discover(k, "sort_by=vote_average.desc&vote_count.gte=\(kind == .movie ? 8000 : 2500)")
        if likedCount > 0 { add("you", "בשבילך", await rank(.all, kind)) }
        for (m, _) in lessons.filter({ $0.1 > 0.6 && $0.0.tmdb != nil && $0.0.type == kind.rawValue }).shuffled().prefix(2) {
            add("like" + m.id, "כי אהבת את \(m.title)", await Self.list("/\(k)/\(m.tmdb ?? 0)/recommendations", kind: k))
        }
        add("fresh", kind == .movie ? "חדשים" : "סדרות חדשות", await fresh)
        add("trend", "חם השבוע", await trending)
        add("he", "ישראלי", await israeli)
        add("best", "הטובים בכל הזמנים", await best)
        add("gems", "פנינים נסתרות", await gems)
        let names: [(Int, String)] = [(35, "קומדיה"), (28, "אקשן"), (53, "מתח"), (18, "דרמה"), (878, "מדע בדיוני"),
                                      (16, "אנימציה"), (27, "אימה"), (80, "פשע"), (12, "הרפתקאות"), (10749, "רומנטי")]
        let p = profile()
        var usedGenres = Set<Int>()
        let order = names.sorted { (p.genres[$0.0] ?? 0) > (p.genres[$1.0] ?? 0) }.compactMap { g, name -> (Int, String)? in
            guard let id = kind == .movie ? g : Genre.forSeries(g), usedGenres.insert(id).inserted else { return nil }
            return (id, name)
        }.prefix(5)
        let floor = kind == .movie ? "vote_count.gte=1000&vote_average.gte=6.5" : "vote_count.gte=250&vote_average.gte=7"
        for (g, name) in order {
            add("g\(g)", name, await Self.discover(k, "with_genres=\(g)&sort_by=popularity.desc&" + floor))
        }
        guard !out.isEmpty else { return }
        railsKept[kind] = (Date(), now, out)
        if run == railsRun { rails = out }
    }

    private var hotKept: [WatchKind: (date: Date, items: [Candidate])] = [:]

    /// What the world watches today, in order.
    func hot(_ kind: WatchKind) async -> [Candidate] {
        if let k = hotKept[kind], Date().timeIntervalSince(k.date) < 3 * 3600 { return k.items }
        let list = Array(await Self.list("/trending/\(kind.tmdb)/day", kind: kind.tmdb).prefix(10))
        if !list.isEmpty { hotKept[kind] = (Date(), list) }
        return list
    }

    /// One category, page after page, most popular first. Only what you disliked stays out.
    func category(_ filter: WatchFilter, _ kind: WatchKind, page: Int) async -> [Candidate] {
        var out: [Candidate] = []
        for (k, q) in filter.queries where k == kind.tmdb { out += await Self.discover(k, q, page: page) }
        let no = Set(entries.filter { $0.vote == .disliked }.map(\.id))
        return out.filter { !no.contains($0.id) }
    }

    /// Endless "more" list under the rails.
    func more(_ kind: WatchKind, page: Int) async -> [Candidate] {
        let q = kind == .movie ? "sort_by=popularity.desc&vote_count.gte=700&vote_average.gte=6.3"
                               : "sort_by=popularity.desc&vote_count.gte=300&vote_average.gte=7"
        let list = await Self.discover(kind.tmdb, q, page: page)
        let skip = hidden
        let p = profile()
        func score(_ c: Candidate) -> Double { Profile.match(Genre.common(c.genres), p.genres) + 0.3 * c.quality }
        return list.filter { !skip.contains($0.id) }.sorted { score($0) > score($1) }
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
