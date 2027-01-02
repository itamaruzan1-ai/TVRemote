import Foundation
import UIKit

/// A movie or series from a TMDB list, with what is needed to rank it.
struct Candidate: Identifiable, Hashable, Codable {
    var id: String { match.id }
    let match: MediaMatch
    let genres: [Int]
    let language: String
    let rating: Double
    let votes: Int
    let popularity: Double
    let original: String
    /// Hebrew, or made in Israel: some Israeli shows are listed under another language.
    let isIsraeli: Bool
    var date: String            // the first day, "2027-01-06"
    let backdrop: String?
    var reason: String?
    var place: Int?             // in a ranking

    static func == (a: Candidate, b: Candidate) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    /// Suggested here at all? Not what nobody gave a name that can be read here (it stands in Chinese or Japanese letters), and not what is
    /// watched only in China. The search still finds them.
    var close: Bool {
        if isIsraeli || HebrewText.isHebrew(match.title) { return true }
        if match.title.range(of: #"[\p{L}&&[^\p{Hebrew}\p{Latin}]]"#, options: .regularExpression) != nil { return false }
        return !["zh", "cn"].contains(language) || votes >= 500
    }

    /// A series from the far east, which the owner doesn't want to be offered, unless the whole world watched it (Squid Game). What he looks for by name is always found.
    var unwanted: Bool {
        guard !isIsraeli, UserDefaults.standard.object(forKey: "noFarEast") as? Bool ?? true else { return false }
        return isAnime || match.type == "series" && !genres.contains(16) && votes < 3000 && ["ko", "zh", "cn", "ja", "th", "vi", "tl", "id", "ms"].contains(language)
    }
    /// Drawn in Japan. It has a page of its own among the genres, and the dubbed ones.
    var isAnime: Bool { language == "ja" && genres.contains(16) }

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
        self.date = date
        backdrop = d["backdrop_path"] as? String
        Backdrops.shared.note(match.id, backdrop)
        genres = d["genre_ids"] as? [Int] ?? (d["genres"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? Int }
        language = d["original_language"] as? String ?? ""
        rating = d["vote_average"] as? Double ?? 0
        votes = d["vote_count"] as? Int ?? 0
        popularity = d["popularity"] as? Double ?? 0
        original = (d["original_title"] as? String) ?? (d["original_name"] as? String) ?? ""
        isIsraeli = language == "he" || (d["origin_country"] as? [String] ?? []).contains("IL")
            || original.range(of: "\\p{Hebrew}", options: .regularExpression) != nil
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

/// The shelves of the discovery page, in the order and choice of the user.
enum Shelves {
    static let all: [(id: String, title: String)] = [
        ("continue", "המשך צפייה"), ("mine", "הרשימה שלי"), ("you", "נראה לנו שאלה יקלעו לטעמך"), ("like", "כי ראית / כי אהבת"), ("athome", "חדשים לצפייה בבית / פרקים חדשים"), ("soon", "בקרוב"), ("top10", "10 המובילים בנטפליקס ישראל"),
        ("buzz", "מדוברים בישראל עכשיו"), ("wish", "אקשן, הרפתקה ונוסטלגיה"), ("moods", "מדפים שמתחלפים כל יום"), ("netflix", "Netflix"), ("apple", "Apple TV"),
        ("he", "ישראלי"), ("hbo", "HBO Max"), ("fresh", "חדשים"), ("disney", "Disney+"), ("mgm", "MGM+"),
        ("best", "הטובים בכל הזמנים"), ("prime", "Prime Video"), ("paramount", "Paramount+"), ("gems", "פנינים נסתרות"),
        ("watched", "נצפו לאחרונה"), ("again", "לצפות שוב"), ("hulu", "Hulu"), ("peacock", "Peacock"), ("genres", "ז׳אנרים לפי הטעם שלך"),
    ]
    static let orderKey = "shelfOrder", hiddenKey = "shelfHidden"

    static var order: [String] {
        let saved = (UserDefaults.standard.string(forKey: orderKey) ?? "").split(separator: ",").map(String.init)
        let known = all.map(\.id)
        var out = saved.filter(known.contains)
        // A shelf that is new since the last arrangement goes where it stands by default, after its neighbour.
        for (i, id) in known.enumerated() where !out.contains(id) {
            let before = known[..<i].last { out.contains($0) }.flatMap { out.firstIndex(of: $0) }
            out.insert(id, at: before.map { $0 + 1 } ?? 0)
        }
        return out
    }
    static var hidden: Set<String> { Set((UserDefaults.standard.string(forKey: hiddenKey) ?? "").split(separator: ",").map(String.init)) }
    /// Changes with every rearrangement.
    static var stamp: String { order.joined(separator: ",") + "|" + hidden.sorted().joined(separator: ",") }

    static func title(_ id: String) -> String { all.first { $0.id == id }?.title ?? id }
}

/// What may stand in each of the three places of the widget "מה רואים הערב".
enum TonightSource: String, CaseIterable, Identifiable {
    case movie, series, israeliSeries, israeliMovie, you, mine
    var id: String { rawValue }
    var title: String {
        switch self {
        case .movie: return "סרט מוביל"
        case .series: return "סדרה מובילה"
        case .israeliSeries: return "סדרה ישראלית"
        case .israeliMovie: return "סרט ישראלי"
        case .you: return "מומלץ בשבילך"
        case .mine: return "מהרשימה שלי"
        }
    }

    static let key = "tonightPlaces"
    static let usual = "movie,series,israeliSeries"
    static func places(_ s: String) -> [TonightSource] {
        let p = s.split(separator: ",").compactMap { TonightSource(rawValue: String($0)) }
        return p.count == 3 ? p : [.movie, .series, .israeliSeries]
    }
}

enum WatchFilter: String, CaseIterable, Identifiable {
    case all, israeli, dubbed, comedy, horror, action, thriller, crime, romance, scifi, animation, anime
    case family, drama, adventure, war, documentary, fresh, classic, short
    var id: String { rawValue }

    private var info: (String, String) {
        switch self {
        case .all: return ("✨", "הכל")
        case .israeli: return ("🇮🇱", "ישראלי")
        case .dubbed: return ("🎙️", "מדובבים")
        case .comedy: return ("😂", "קומדיה")
        case .horror: return ("👻", "אימה")
        case .action: return ("💥", "אקשן")
        case .thriller: return ("😱", "מתח")
        case .crime: return ("🕵️", "פשע")
        case .romance: return ("❤️", "רומנטי")
        case .scifi: return ("🚀", "מדע בדיוני")
        case .animation: return ("🎨", "מצוירים")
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
        // Few people vote for Israeli titles, and "popular" alone brings up ones nobody here knows:
        // a list by votes and a list by popularity, weighed together in Taste.israeli.
        case .israeli: return [("tv", Self.israeliKnown), ("movie", Self.israeliKnown), ("tv", Self.israeliHot), ("movie", Self.israeliHot)]
        // After the titles known to be dubbed (Taste.dubbed): studios and children's channels whose titles usually are, in Israel.
        case .dubbed: return [("movie", "with_genres=16&with_companies=3|6125|521|6704|2251|9383&sort_by=popularity.desc&vote_count.gte=300"),
                              ("tv", "with_genres=16&with_networks=54|13|44&sort_by=popularity.desc&vote_count.gte=30")]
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

    static let israeliKnown = "with_origin_country=IL&with_original_language=he&without_genres=10763,10767&sort_by=vote_count.desc&vote_count.gte=4"
    static let israeliHot = "with_origin_country=IL&with_original_language=he&without_genres=10763,10767&sort_by=popularity.desc&vote_count.gte=8"

    /// Your own order and choice of categories.
    static func arranged(order: String, hidden: String) -> [WatchFilter] {
        let saved = order.split(separator: ",").compactMap { WatchFilter(rawValue: String($0)) }
        let off = Set(hidden.split(separator: ",").map(String.init))
        var all = saved
        for (i, f) in allCases.enumerated() where !all.contains(f) {       // a new one stands after its usual neighbour
            let before = allCases[..<i].last { all.contains($0) }.flatMap { all.firstIndex(of: $0) }
            all.insert(f, at: before.map { $0 + 1 } ?? 0)
        }
        return all.filter { $0 == .all || !off.contains($0.rawValue) }
    }

    /// Does a title that came from elsewhere (say, "liked X") belong here?
    func allows(_ c: Candidate) -> Bool {
        switch self {
        case .all: return true
        case .israeli: return c.isIsraeli
        case .classic: return (c.match.year.flatMap(Int.init) ?? 9999) < 2000
        case .fresh, .short, .anime, .dubbed: return false       // only their own lists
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

    struct Rail: Identifiable, Codable {
        let id: String
        let title: String
        var logo: URL?
        var items: [Candidate]
        var badge: String?       // a channel: its number, where the logo doesn't come
        var shelf = ""          // its place in Shelves
        var ranked = false      // the first ten carry their numbers
    }

    @Published private(set) var entries: [Entry] = []
    @Published private(set) var rails: [Rail] = []
    private var facts: [String: TitleFacts] = [:]
    private var stamp = 0                 // grows with every like/dislike

    private let key = "tasteEntries"
    private(set) var ledger = Ledger("tasteChanges")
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
        ledger.note(m, on: vote != nil)
        if vote == .disliked { takeAway(m.id) }
        saveVotes()
    }
    /// Off every shelf at once, without gathering them anew.
    private func takeAway(_ id: String) {
        for i in rails.indices where rails[i].items.contains(where: { $0.id == id }) { rails[i].items.removeAll { $0.id == id } }
        for k in WatchKind.allCases {
            if var r = railsKept[k] {
                for i in r.rails.indices { r.rails[i].items.removeAll { $0.id == id } }
                railsKept[k] = r
            }
            hotKept[k]?.items.removeAll { $0.id == id }
        }
    }
    private func saveVotes() {
        stamp += 1
        if let d = try? JSONEncoder().encode(entries) { UserDefaults.standard.set(d, forKey: key) }
        ledger.save("tasteChanges")
    }

    /// What was changed since then, for the other devices of the home. No vote: it was taken back.
    func since(_ d: Date) -> [(match: MediaMatch, vote: Vote?, date: Date)] {
        entries.filter { (ledger.lines[$0.id]?.came ?? $0.date) > d }.map { (match: $0.match, vote: Optional($0.vote), date: $0.date) }
            + ledger.removed(since: d).map { (match: $0.match, vote: nil, date: $0.date) }
    }
    /// From another device. The later change counts.
    func merge(_ list: [(match: MediaMatch, vote: Vote?, date: Date)]) {
        var any = false
        for c in list {
            let old = entries.first { $0.id == c.match.id }
            guard ledger.takes(c.match, on: c.vote != nil, date: c.date, known: old?.date) else { continue }
            ledger.note(c.match, on: c.vote != nil, date: c.date)
            entries.removeAll { $0.id == c.match.id }
            if let v = c.vote { entries.append(Entry(match: c.match, vote: v, date: c.date)) }
            any = true
        }
        if any { saveVotes() }
    }

    /// Titles that must not be offered again. A left swipe expires after two months.
    private var hidden: Set<String> {
        let old = Date().addingTimeInterval(-60 * 86400)
        return Set(entries.filter { $0.vote != .skip || $0.date > old }.map(\.id) + RecentTitles.shared.items.map(\.id)
                   + Watched.shared.entries.filter { $0.value.minutes >= 8 }.map(\.key))
    }

    /// Everything that teaches something, strongest and newest first. What was watched on the TV counts from 60% of a movie or an episode.
    private var lessons: [(MediaMatch, Double)] {
        var out = entries.map { e -> (MediaMatch, Double) in
            let age = Date().timeIntervalSince(e.date) / 86400
            return (e.match, e.vote.weight * (0.6 + 0.4 * exp(-age / 180)))
        }
        var known = Set(entries.map(\.id))
        for (id, e) in Watched.shared.entries where !known.contains(id) && e.weight > 0 {
            let age = Date().timeIntervalSince(e.last) / 86400
            out.append((e.match, e.weight * (0.6 + 0.4 * exp(-age / 180))))
            known.insert(id)
        }
        // Only opened: a hint, too weak to bring recommendations of its own. Tried and left: nothing.
        out += RecentTitles.shared.items.filter { !known.contains($0.id) && Watched.shared.entries[$0.id] == nil }.map { ($0, 0.1) }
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
        return (j?["results"] as? [[String: Any]] ?? []).compactMap { Candidate($0, kind: kind) }.filter { c in
            c.close && (!c.unwanted || c.isAnime && drawn.contains { path.contains($0) })
        }
    }
    /// The pages of anime and of the dubbed ones, where it belongs.
    nonisolated private static let drawn = ["with_keywords=210024", "with_genres=16&with_companies", "with_genres=16&with_networks"]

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
    private func rank(_ filter: WatchFilter, _ kind: WatchKind) async -> [Candidate] {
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

    // MARK: discovery

    /// A streaming service. Its number and logo come from TMDB's own list, by number or exact name.
    private struct Service {
        let title: String
        let ids: Set<Int>
        let names: Set<String>
    }

    private static let services: [String: Service] = [
        "netflix": .init(title: "Netflix", ids: [8], names: ["netflix"]),
        "apple": .init(title: "Apple TV", ids: [350], names: ["apple tv+", "apple tv plus"]),      // plain "Apple TV" is the shop
        "hbo": .init(title: "HBO Max", ids: [1899], names: ["hbo max", "max"]),
        "disney": .init(title: "Disney+", ids: [337], names: ["disney+", "disney plus"]),
        "prime": .init(title: "Prime Video", ids: [9], names: ["amazon prime video"]),
        "mgm": .init(title: "MGM+", ids: [34], names: ["mgm+", "mgm plus"]),
        "paramount": .init(title: "Paramount+", ids: [2303], names: ["paramount+", "paramount plus", "paramount plus premium", "paramount plus essential"]),
        "hulu": .init(title: "Hulu", ids: [15], names: ["hulu"]),
        "peacock": .init(title: "Peacock", ids: [386, 387], names: ["peacock premium", "peacock premium plus"]),
    ]
    private var providers: [WatchKind: [(id: Int, name: String, logo: String?)]] = [:]

    /// "Disney+" inside a Hebrew line: without this the plus jumps to the other side.
    nonisolated static func ltr(_ s: String) -> String { "\u{2066}" + s + "\u{2069}" }

    // MARK: the page of one service

    struct HubPage {
        var title = ""
        var ten: [Candidate] = []
        var rails: [Rail] = []
        var note: String?           // why the published ranking is missing
    }
    private var hubKept: [String: (date: Date, page: HubPage)] = [:]
    private var hubLogoKept: [String: URL] = [:]
    private var hubSceneKept: [String: URL] = [:]

    /// The logos of all the services, as TMDB has them.
    func hubLogos(_ kind: WatchKind) async -> [String: URL] {
        await loadProviders(kind)
        var out: [String: URL] = [:]
        for h in Hub.all { if let s = Self.services[h.id], let l = lookup(s, kind).logo { out[h.id] = l } }
        guard !out.isEmpty else { return Self.savedLogos(kind) }
        UserDefaults.standard.set(out.mapValues(\.absoluteString), forKey: "hubLogos." + kind.rawValue)
        return out
    }
    /// From the last time, so that the icons are there before anything was asked.
    static func savedLogos(_ kind: WatchKind) -> [String: URL] {
        (UserDefaults.standard.dictionary(forKey: "hubLogos." + kind.rawValue) as? [String: String] ?? [:]).compactMapValues(URL.init(string:))
    }

    /// The owner pulled the page down.
    func stale(_ kind: WatchKind) {
        hotKept[kind] = nil
        railsKept[kind]?.date = .distantPast
    }

    /// Light enough to be seen on the dark tile, black versions are not.
    nonisolated private static func shines(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage else { return false }
        var px = [UInt8](repeating: 0, count: 64 * 32 * 4)
        let drawn = px.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: 64, height: 32, bitsPerComponent: 8, bytesPerRow: 256, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.draw(cg, in: CGRect(x: 0, y: 0, width: 64, height: 32))
            return true
        }
        guard drawn else { return false }
        var light = 0.0, solid = 0.0
        for i in stride(from: 0, to: px.count, by: 4) {
            light += (0.3 * Double(px[i]) + 0.59 * Double(px[i + 1]) + 0.11 * Double(px[i + 2])) / 255
            solid += Double(px[i + 3]) / 255
        }
        return solid > 20 && light / solid > 0.4
    }

    /// The brand's logo, only when the number really belongs to that brand.
    func brandLogo(_ b: Hub.Brand) async -> URL? {
        guard let l = b.logo else {
            // Without a number the studio is looked for by its name, and only the very same name counts.
            guard b.title.count > 5, b.id != "originals", let q = b.title.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
            if let k = hubLogoKept[b.title] { return k }
            let found = (await TMDB.get("/search/company?query=\(q)"))?["results"] as? [[String: Any]] ?? []
            guard let path = found.first(where: { ($0["name"] as? String)?.caseInsensitiveCompare(b.title) == .orderedSame && $0["logo_path"] is String })?["logo_path"] as? String,
                  let url = URL(string: "https://image.tmdb.org/t/p/w300\(path)") else { return nil }
            hubLogoKept[b.title] = url
            return url
        }
        if let k = hubLogoKept[l.path] { return k }
        if l.path.hasPrefix("movie/") {
            // Star Wars has no studio of that name: its logo is the one of the first film.
            guard let d = await TMDB.get("/\(l.path)?append_to_response=images&include_image_language=en"),
                  (d["original_title"] as? String)?.localizedCaseInsensitiveContains(l.name) == true,
                  let logos = (d["images"] as? [String: Any])?["logos"] as? [[String: Any]] else { return nil }
            for path in logos.compactMap({ $0["file_path"] as? String }).filter({ $0.hasSuffix(".png") }).prefix(8) {
                guard let url = URL(string: "https://image.tmdb.org/t/p/w300\(path)"), let i = await Pictures.shared.load(url), Self.shines(i) else { continue }
                hubLogoKept[l.path] = url
                return url
            }
            return nil
        }
        guard let d = await TMDB.get("/\(l.path)"), let name = d["name"] as? String, name.localizedCaseInsensitiveContains(l.name),
              let path = d["logo_path"] as? String, let url = URL(string: "https://image.tmdb.org/t/p/w300\(path)") else { return nil }
        hubLogoKept[l.path] = url
        return url
    }

    /// A scene out of what leads there now. Disney's own page has plain tiles, and so does ours.
    func brandScene(_ b: Hub.Brand, _ kind: WatchKind) async -> URL? {
        guard let h = Hub.all.first(where: { $0.id != "disney" && $0.brands.contains { $0.id == b.id && $0.title == b.title } }) else { return nil }
        let kind: WatchKind = b.source(kind) != nil ? kind : kind == .movie ? .series : .movie, key = "\(h.id)|\(b.id)|\(kind.rawValue)"
        if let k = hubSceneKept[key] { return k }
        guard let source = b.source(kind) else { return nil }
        let list: [Candidate]
        switch source {
        case .lists(let q): list = await Self.twoPages(kind.tmdb, "sort_by=popularity.desc&" + (q.contains("vote_count.gte") ? "" : "vote_count.gte=15&") + q)
        case .sagas(let names): list = await Self.sagas(names)
        case .titles(let names): list = await Self.named(names, kind)
        case .service: list = []
        }
        guard let path = list.filter({ $0.backdrop != nil }).max(by: { $0.popularity < $1.popularity })?.backdrop,
              let url = URL(string: path.hasPrefix("http") ? path : "https://image.tmdb.org/t/p/w780\(path)") else { return nil }
        hubSceneKept[key] = url
        return url
    }

    /// The ten leaders and the shelves of a service, or of one brand in it.
    func hub(_ h: Hub, brand: Hub.Brand?, _ kind: WatchKind) async -> HubPage {
        let key = h.id + "|" + (brand?.id ?? "") + "|" + kind.rawValue + "|" + (TopCharts.key.isEmpty ? "" : "k\(TopCharts.key.hashValue)")
        if let k = hubKept[key], Date().timeIntervalSince(k.date) < 6 * 3600 { return k.page }
        guard let service = Self.services[h.id] else { return HubPage() }
        await loadProviders(kind)
        let offer = lookup(service, kind).query.components(separatedBy: "&sort_by").first ?? ""
        let k = kind.tmdb, votes = kind == .movie ? 60 : 15

        /// A list with what it didn't say itself: the most popular first, and not by titles nobody voted for.
        /// Where something is said twice, the later one counts.
        func full(_ q: String) -> String {
            var keys: [String] = [], values: [String: String] = [:]
            for part in ("sort_by=popularity.desc&vote_count.gte=\(votes)&" + q).split(separator: "&") {
                let two = part.split(separator: "=", maxSplits: 1).map(String.init)
                guard two.count == 2 else { continue }
                if values[two[0]] == nil { keys.append(two[0]) }
                values[two[0]] = two[1]
            }
            return keys.map { $0 + "=" + (values[$0] ?? "") }.joined(separator: "&")
        }
        func load(_ source: Hub.Source, _ kind: WatchKind) async -> [Candidate] {
            switch source {
            case .lists(let q): return await Self.twoPages(kind.tmdb, full(q))
            case .service(let q): return await Self.twoPages(kind.tmdb, full(offer + "&" + q))
            case .sagas(let names): return kind == .movie ? await Self.sagas(names) : []
            case .titles(let names): return await Self.named(names, kind)
            }
        }

        var page = HubPage(), plans: [Hub.Shelf] = []
        var popular: [Candidate] = []
        if let brand, let source = brand.source(kind) {
            popular = await load(source, kind)
            if case .titles = source { popular.sort { $0.popularity > $1.popularity } }
            page.title = "המובילים של \(brand.title)"
            // The kind that was chosen comes first, and the other one after it.
            plans = brand.shelves.filter { ($0.kind ?? kind) == kind } + brand.shelves.filter { ($0.kind ?? kind) != kind }
        } else {
            popular = await Self.twoPages(k, full(offer))
            // As in the services' own apps: what is new there, then what is best there, and the rest after them.
            func isNew(_ s: Hub.Shelf) -> Bool {
                guard case .service(let q) = s.source else { return false }
                return !q.contains("&") && (q.hasPrefix("primary_release_date.gte=") || q.hasPrefix("first_air_date.gte="))
            }
            let mine = h.shelves(kind), name = Self.ltr(h.title)
            plans = mine.filter(isNew).map { ["חדשים", "חדשות"].contains($0.title) ? Hub.Shelf("\($0.title) ב-\(name)", $0.source) : $0 }
                + [Hub.Shelf(kind == .movie ? "סרטים מעולים ב-\(name)" : "סדרות מעולות ב-\(name)",
                             .service("sort_by=vote_average.desc&vote_count.gte=\(kind == .movie ? 1500 : 400)"))]
                + mine.filter { !isNew($0) }
            let ten = h.id == "netflix" ? await Self.netflixIsrael(kind)
                : await Self.official(h.id, kind)
            let what = kind == .movie ? ("הסרטים המובילים", "הסרטים החמים") : ("הסדרות המובילות", "הסדרות החמות")
            page.title = "10 \(ten.count >= 5 ? what.0 : what.1) ב-\(Self.ltr(h.title))" + (ten.count >= 5 ? "" : " עכשיו")
            page.ten = ten.count >= 5 ? ten : await Self.hotNow(h.id, offer, kind)
            if let c = await TopCharts.shared.chart(h.id, movies: kind == .movie) {
                page.note = c.trouble.map { "הדירוג היומי: " + $0 } ?? "הדירוג\(Self.inCountry(h.id)): Streaming Availability API"
            }
        }
        if page.ten.isEmpty { page.ten = Array(popular.prefix(10)) }

        var got: [Int: [Candidate]] = [:]
        await withTaskGroup(of: (Int, [Candidate]).self) { group in
            for (i, plan) in plans.enumerated() { group.addTask { (i, await load(plan.source, plan.kind ?? kind)) } }
            for await (i, list) in group { got[i] = list }
        }
        // In a service's page a title stands once. A brand has fewer titles, and there only shelves of the same sort share them out;
        // a whole series of films is always shown whole.
        var used = brand == nil ? Set(page.ten.map(\.id)) : []
        func rail(_ i: Int, _ title: String, _ items: [Candidate], whole: Bool = false) {
            var mine = Set<String>()
            let left = items.filter { (whole || !used.contains($0.id)) && mine.insert($0.id).inserted }.prefix(whole ? 40 : 20)
            guard left.count >= (whole ? 1 : brand == nil ? 4 : 3) else { return }
            if !whole { used.formUnion(left.map(\.id)) }
            page.rails.append(Rail(id: "hub\(key)\(i)", title: title, items: Array(left)))
        }
        if brand == nil {
            let whole = plans.map { if case .service = $0.source { false } else if case .lists = $0.source { false } else { true } }
            func dealt() -> (shelves: [[Candidate]], thin: [Int]) {
                Self.deal(plans.indices.map { (whole[$0], got[$0] ?? []) }, taken: used)
            }
            // What stands low on the page finds its first forty taken by those above it, and looks further down its own list.
            let thin = dealt().thin
            await withTaskGroup(of: (Int, [Candidate]).self) { group in
                for i in thin {
                    let query: String
                    switch plans[i].source {
                    case .service(let q): query = full(offer + "&" + q)
                    case .lists(let q): query = full(q)
                    default: continue
                    }
                    group.addTask { (i, await Self.twoPages(kind.tmdb, query, from: 3)) }
                }
                for await (i, more) in group { got[i, default: []] += more }
            }
            let shelves = dealt().shelves
            for (i, plan) in plans.enumerated() where !shelves[i].isEmpty {
                page.rails.append(Rail(id: "hub\(key)\(i)", title: plan.title, items: shelves[i]))
                used.formUnion(shelves[i].map(\.id))
            }
        } else {
          for (i, plan) in plans.enumerated() {
            var whole = false
            switch plan.source {
            case .sagas, .titles: whole = true
            default: break
            }
            let other = (plan.kind ?? kind) != kind && !plan.title.contains("סדרות") && !plan.title.contains("סרט")
            rail(i, plan.title + (other ? (kind == .movie ? " · סדרות" : " · סרטים") : ""), got[i] ?? [], whole: whole)
          }
        }
        rail(99, brand == nil ? "עוד פופולריים" : "עוד מ-\(brand?.title ?? "")", popular)
        if !page.ten.isEmpty { hubKept[key] = (Date(), page) }
        return page
    }

    nonisolated private static func twoPages(_ kind: String, _ query: String, from first: Int = 1) async -> [Candidate] {
        async let a = discover(kind, query, page: first)
        async let b = discover(kind, query, page: first + 1)
        return await a + b
    }

    /// Shares the titles out among the shelves of a service, from the top down. A shelf takes first what wasn't seen yet;
    /// when that is little (a small service, or a narrow subject) it is filled with what was seen once, as the services do themselves.
    /// A shelf that would mostly repeat one above it is left out. `thin`: those that had to repeat, though their list goes on.
    nonisolated static func deal(_ lists: [(whole: Bool, items: [Candidate])], taken: Set<String>) -> (shelves: [[Candidate]], thin: [Int]) {
        var seen: [String: Int] = [:], out: [[Candidate]] = [], thin: [Int] = []
        for (i, list) in lists.enumerated() {
            var mine = Set<String>()
            let items = list.items.filter { mine.insert($0.id).inserted }
            if list.whole { out.append(Array(items.prefix(40))); continue }
            let new = items.filter { seen[$0.id] == nil && !taken.contains($0.id) }.prefix(20)
            var shelf = Array(new)
            if new.count < 12 {
                if list.items.count >= 38 { thin.append(i) }
                let again = items.filter { seen[$0.id] == 1 || (seen[$0.id] == nil && taken.contains($0.id)) }.prefix(12 - new.count)
                let ids = Set(new.map(\.id)).union(again.map(\.id))
                shelf = items.filter { ids.contains($0.id) }
            }
            let own = Set(shelf.map(\.id))
            let copy = out.contains { above in above.filter { own.contains($0.id) }.count * 10 > own.count * 6 }
            guard shelf.count >= 4, !copy else { out.append([]); continue }
            for c in shelf { seen[c.id, default: 0] += 1 }
            out.append(shelf)
        }
        return (out, thin)
    }

    /// These very titles, in this order. "Andor|2022": the name in the original and the year; without a match a title is left out.
    nonisolated private static func named(_ names: [String], _ kind: WatchKind) async -> [Candidate] {
        await withTaskGroup(of: (Int, Candidate?).self) { group in
            for (i, one) in names.enumerated() {
                group.addTask {
                    func bare(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
                    let two = one.split(separator: "|").map(String.init)
                    guard two.count == 2, let year = Int(two[1]) else { return (i, nil) }
                    let q = two[0].addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? two[0], want = bare(two[0])
                    let found = await list("/search/\(kind.tmdb)?query=\(q)", kind: kind.tmdb)
                        .filter { abs(($0.match.year.flatMap(Int.init) ?? 0) - year) <= 1 }
                    let hit = found.first { bare($0.original) == want }
                        ?? found.first { bare($0.original).contains(want) || (bare($0.original).count > 4 && want.contains(bare($0.original))) }
                    return (i, hit)
                }
            }
            var got: [Int: Candidate] = [:]
            for await (i, c) in group { got[i] = c }
            return got.sorted { $0.key < $1.key }.map(\.value)
        }
    }

    /// The films of whole series, by the name of the series, each in its order.
    nonisolated private static func sagas(_ names: [String]) async -> [Candidate] {
        await withTaskGroup(of: (Int, [Candidate]).self) { group in
            for (i, name) in names.enumerated() {
                group.addTask {
                    let q = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? name
                    guard let found = await TMDB.get("/search/collection?query=\(q)")?["results"] as? [[String: Any]],
                          let id = (found.first { ($0["name"] as? String) == name }
                            ?? found.first { ($0["name"] as? String)?.hasPrefix(name.replacingOccurrences(of: " Collection", with: "")) == true })?["id"] as? Int,
                          let parts = await TMDB.get("/collection/\(id)?language=he-IL")?["parts"] as? [[String: Any]] else { return (i, []) }
                    return (i, parts.compactMap { Candidate($0, kind: "movie") }.filter { $0.votes > 20 }
                        .sorted { ($0.match.year ?? "") < ($1.match.year ?? "") })
                }
            }
            var got: [Int: [Candidate]] = [:]
            for await (i, list) in group { got[i] = list }
            return got.sorted { $0.key < $1.key }.flatMap(\.value)
        }
    }

    private func loadProviders(_ kind: WatchKind) async {
        guard providers[kind] == nil, let j = await TMDB.get("/watch/providers/\(kind.tmdb)?watch_region=US"),
              let list = j["results"] as? [[String: Any]] else { return }
        providers[kind] = list.compactMap { p in
            guard let id = p["provider_id"] as? Int else { return nil }
            return (id, (p["provider_name"] as? String ?? "").lowercased(), p["logo_path"] as? String)
        }
    }

    /// The list of the service's titles, and its logo.
    private func lookup(_ service: Service, _ kind: WatchKind) -> (query: String, logo: URL?) {
        let found = (providers[kind] ?? []).filter { service.ids.contains($0.id) || service.names.contains($0.name) }
        let ids = found.isEmpty ? Array(service.ids) : found.map(\.id)
        return ("watch_region=US&with_watch_monetization_types=flatrate&with_watch_providers=\(ids.map(String.init).joined(separator: "|"))"
                    + "&sort_by=popularity.desc&vote_count.gte=20",
                found.compactMap(\.logo).first.flatMap { URL(string: "https://image.tmdb.org/t/p/w92\($0)") })
    }

    @Published private(set) var loadingPersonal = false
    private var stampNow: String { "\(stamp + Watched.shared.changes)|" + Shelves.stamp + "|" + TopCharts.key }
    private var railsKept: [WatchKind: (date: Date, stamp: String, rails: [Rail])] = [:]

    // MARK: the page as it was

    /// The last page is kept on the phone, so the next start shows it at once and asks the net behind it.
    private struct Page: Codable { var date: Date, order: String, rails: [Rail], hotDate: Date, hot: [Candidate] }
    private var opened: Set<WatchKind> = []
    nonisolated private static func pageFile(_ k: WatchKind) -> URL { URL.cachesDirectory.appendingPathComponent("home-\(k.rawValue).json") }
    private func openPage(_ kind: WatchKind) {
        guard opened.insert(kind).inserted, let d = try? Data(contentsOf: Self.pageFile(kind)), let p = try? JSONDecoder().decode(Page.self, from: d) else { return }
        let no = Set(entries.filter { $0.vote == .disliked }.map(\.id))
        let shelves = p.rails.map { r in var r = r; r.items.removeAll { no.contains($0.id) }; return r }
        for c in shelves.flatMap(\.items) + p.hot { Backdrops.shared.note(c.id, c.backdrop) }
        if railsKept[kind] == nil, !shelves.isEmpty {
            // Of the last hours and in the same order: nothing has to be asked at all.
            railsKept[kind] = (p.date, p.order == Shelves.stamp && Date().timeIntervalSince(p.date) < 3 * 3600 ? stampNow : "", shelves)
            shown[kind] = Set(shelves.flatMap { $0.items.map(\.id) })
        }
        if hotKept[kind] == nil, !p.hot.isEmpty { hotKept[kind] = (p.hotDate, p.hot.filter { !no.contains($0.id) }) }
    }
    private func keepPage(_ kind: WatchKind) {
        guard let r = railsKept[kind], !r.rails.isEmpty else { return }
        let h = hotKept[kind], page = Page(date: r.date, order: Shelves.stamp, rails: r.rails, hotDate: h?.date ?? .distantPast, hot: h?.items ?? [])
        Task.detached(priority: .background) { if let d = try? JSONEncoder().encode(page) { try? d.write(to: Self.pageFile(kind), options: .atomic) } }
    }
    /// The leaders that are here already, however old.
    func hotAtHand(_ kind: WatchKind) -> [Candidate] { openPage(kind); return hotKept[kind]?.items ?? [] }
    private var railsRun = 0
    /// What the page already shows, so that "more to discover" really is more.
    private var shown: [WatchKind: Set<String>] = [:]

    private static func arranged(_ all: [Rail]) -> [Rail] {
        // Also what was kept from before.
        let list = all.compactMap { r -> Rail? in
            guard r.items.contains(where: \.unwanted) else { return r }
            var n = r
            n.items.removeAll(where: \.unwanted)
            return n.items.count >= 3 ? n : nil
        }
        let order = Shelves.order, off = Shelves.hidden
        return list.filter { !off.contains($0.shelf) }.enumerated().sorted {
            (order.firstIndex(of: $0.element.shelf) ?? 99, $0.offset) < (order.firstIndex(of: $1.element.shelf) ?? 99, $1.offset)
        }.map(\.element)
    }

    /// The shelves. Every title appears once on the whole page: whoever comes first keeps it.
    func loadRails(_ kind: WatchKind) async {
        railsRun += 1
        let run = railsRun
        loadingPersonal = false
        openPage(kind)
        if let k = railsKept[kind] {
            rails = Self.arranged(k.rails)          // a new order shows at once; the lists catch up
            if k.stamp == stampNow, Date().timeIntervalSince(k.date) < 6 * 3600 { return }
        } else {
            rails = []
        }
        let now = stampNow
        let skip = hidden
        let off = Shelves.hidden, order = Shelves.order
        let k = kind.tmdb
        var used = Set(await hot(kind).map(\.id))
        await loadProviders(kind)

        // Everything that is the same for everyone, all at once.
        let p = profile()
        let names: [(Int, String)] = [(35, "קומדיה"), (28, "אקשן"), (53, "מתח"), (18, "דרמה"), (878, "מדע בדיוני"),
                                      (16, "אנימציה"), (27, "אימה"), (80, "פשע"), (12, "הרפתקאות"), (10749, "רומנטי")]
        var usedGenres = Set<Int>()
        let genres = names.sorted { (p.genres[$0.0] ?? 0) > (p.genres[$1.0] ?? 0) }.compactMap { g, name -> (Int, String)? in
            guard let id = kind == .movie ? g : Genre.forSeries(g), usedGenres.insert(id).inserted else { return nil }
            return (id, name)
        }.prefix(5)
        let floor = kind == .movie ? "vote_count.gte=1000&vote_average.gte=6.5" : "vote_count.gte=250&vote_average.gte=7"

        struct Plan { let id: String, title: String, logo: URL?, query: String }
        func service(_ id: String) -> Plan? {
            guard let s = Self.services[id] else { return nil }
            let l = lookup(s, kind)
            return Plan(id: id, title: "פופולרי ב-\(s.title)", logo: l.logo, query: l.query)
        }
        func list(_ id: String, _ title: String, _ query: String) -> Plan? { Plan(id: id, title: title, logo: nil, query: query) }
        let fresh = WatchFilter.fresh.queries.first { $0.0 == k }?.1 ?? ""
        let day = { (n: Double) in String(Hub.since(-n, kind).split(separator: "=").last ?? "") }
        var plans: [Plan?] = [
            kind == .movie
                ? list("athome", "חדשים לצפייה בבית", "region=US&with_release_type=4&release_date.gte=\(day(-75))&release_date.lte=\(day(0))&vote_count.gte=20&sort_by=popularity.desc")
                : list("athome", "פרקים חדשים השבוע", "air_date.gte=\(day(-7))&air_date.lte=\(day(0))&without_genres=10763,10764,10766,10767&vote_count.gte=40&sort_by=popularity.desc"),
            list("soon", "בקרוב", kind == .movie ? ""
                 : "first_air_date.gte=\(day(1))&first_air_date.lte=\(day(210))&sort_by=popularity.desc"),
            list("top10", kind == .movie ? "10 הסרטים המובילים בנטפליקס ישראל" : "10 הסדרות המובילות בנטפליקס ישראל", ""),
            kind == .movie ? list("buzz", "מדוברים בישראל עכשיו", "") : nil,
            service("netflix"), service("apple"), list("he", "ישראלי", ""),
            service("hbo"), list("fresh", kind == .movie ? "חדשים" : "סדרות חדשות", fresh), service("disney"), service("mgm"),
            list("best", "הטובים בכל הזמנים", "sort_by=vote_average.desc&vote_count.gte=\(kind == .movie ? 8000 : 2500)"),
            service("prime"), service("paramount"),
            list("gems", "פנינים נסתרות", kind == .movie
                 ? "sort_by=vote_average.desc&vote_count.gte=300&vote_count.lte=1500&vote_average.gte=7.6"
                 : "sort_by=vote_average.desc&vote_count.gte=120&vote_count.lte=600&vote_average.gte=8"),
            service("hulu"), service("peacock"),
        ]
        plans += genres.map { list("g\($0.0)", $0.1, "with_genres=\($0.0)&sort_by=popularity.desc&" + floor) }
        // Asked for by name: here every day.
        plans += Self.wishes(kind).enumerated().map { list("wish\($0.offset)", $0.element.0, $0.element.1) }
        // Four moods a day, others tomorrow.
        let moods = Self.moods(kind), number = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        plans += (0..<4).map { i in
            let m = moods[(number * 4 + i) % moods.count]
            return list("mood\(i)", m.0, m.1)
        }
        func shelf(_ id: String) -> String {
            id.hasPrefix("wish") ? "wish" : id.hasPrefix("mood") ? "moods" : id.hasPrefix("like") ? "like" : id.hasPrefix("g") && Int(id.dropFirst()) != nil ? "genres" : id
        }
        func place(_ id: String) -> Int { order.firstIndex(of: shelf(id)) ?? order.count }
        // In the user's own order: it also decides which shelf keeps a title that fits two.
        let all = plans.compactMap { $0 }.filter { !off.contains(shelf($0.id)) }.enumerated()
            .sorted { (place($0.element.id), $0.offset) < (place($1.element.id), $1.offset) }.map(\.element)

        var got: [String: [Candidate]] = [:], charts: [String: [Candidate]] = [:], hots: [String: [Candidate]] = [:], cut = false, asked = 0
        await withTaskGroup(of: (String, Int, [Candidate]).self) { group in
            for plan in all {
                let (id, query) = (plan.id, plan.query)
                if id == "top10" {
                    asked += 1
                    group.addTask { (id, 1, await Self.netflixIsrael(kind)) }
                    continue
                }
                if id == "buzz" {
                    asked += 1
                    group.addTask { (id, 1, await Self.lookedUp()) }
                    continue
                }
                if id == "soon" && kind == .movie {
                    asked += 1
                    group.addTask { (id, 1, await Self.soonAtHome()) }
                    continue
                }
                if id == "he" {
                    asked += 1
                    group.addTask { (id, 1, await Self.israeli(kind, page: 1)) }
                    continue
                }
                asked += 2
                for page in 1...2 { group.addTask { (id, page, await Self.discover(k, query, page: page)) } }
                if id != "netflix", Self.ownNetworks[id] != nil { 
                    let offer = query.components(separatedBy: "&sort_by").first ?? query
                    asked += 1
                    group.addTask {
                        let ten = await Self.official(id, kind)
                        return ten.count >= 5 ? (id, 0, ten) : (id, 3, await Self.hotNow(id, offer, kind))
                    }
                }
            }
            // One slow answer doesn't hold the whole page.
            group.addTask { try? await Task.sleep(nanoseconds: 7_000_000_000); return ("late", -1, []) }
            var pages: [String: [Int: [Candidate]]] = [:], left = 0
            for await (id, page, items) in group {
                if id == "late" {
                    guard pages.values.filter({ !($0[1] ?? []).isEmpty }).count >= 6 else { continue }
                    cut = true
                    group.cancelAll()
                    break
                }
                pages[id, default: [:]][page] = items
                left += 1
                if left == asked { group.cancelAll(); break }
            }
            charts = pages.compactMapValues { $0[0] }
            hots = pages.compactMapValues { $0[3] }
            for (id, byPage) in pages { got[id] = (byPage[1] ?? []) + (byPage[2] ?? []) }
        }
        func rail(_ id: String, _ title: String, _ logo: URL?, _ items: [Candidate]) -> Rail? {
            // A ranking is shown whole, whatever stands elsewhere.
            if id == "top10" || (id != "netflix" && Self.services[id] != nil) {
                var ten = id == "top10" ? items : charts[id] ?? []
                var name = title
                if ten.count >= 5 {
                    if id != "top10" { name = "10 \(kind == .movie ? "הסרטים המובילים" : "הסדרות המובילות") ב-\(Self.ltr(Self.services[id]?.title ?? ""))" }
                } else if id != "top10" {
                    // No published ranking today: what is hot there now.
                    ten = hots[id] ?? []
                    name = "10 \(kind == .movie ? "הסרטים החמים" : "הסדרות החמות") ב-\(Self.ltr(Self.services[id]?.title ?? "")) עכשיו"
                }
                guard ten.count >= 4 else { return nil }
                used.formUnion(ten.map(\.id))
                // The rest of what is popular there goes on after the ten, without numbers.
                var met = Set(ten.map(\.id))
                let more = id == "top10" ? [] : items.filter { !skip.contains($0.id) && !used.contains($0.id) && met.insert($0.id).inserted }.prefix(10)
                used.formUnion(more.map(\.id))
                return Rail(id: kind.rawValue + id, title: name, logo: logo, items: ten + more, shelf: id, ranked: true)
            }
            var mine = Set<String>()
            // Israeli titles have a page of their own; these shelves are of the rest of the world.
            let world = ["wish", "moods"].contains(shelf(id))
            let today = day(0)
            // The world's lists of what is coming are full of names in other letters, and old films come out again.
            func fits(_ c: Candidate) -> Bool {
                guard id == "soon" || id == "athome" else { return true }
                guard c.match.title.range(of: "[A-Za-z\\p{Hebrew}]", options: .regularExpression) != nil else { return false }
                return id == "soon" ? kind == .movie || c.date > today : c.backdrop != nil && (kind == .series || c.date > day(-500))
            }
            let left = items.filter { fits($0) && !(world && $0.isIsraeli) && !skip.contains($0.id) && !used.contains($0.id) && mine.insert($0.id).inserted }.prefix(18)
            guard left.count >= 4 else { return nil }
            used.formUnion(left.map(\.id))
            return Rail(id: kind.rawValue + id, title: title, logo: logo, items: Array(left), shelf: shelf(id))
        }
        let common = all.compactMap { rail($0.id, $0.title, $0.logo, got[$0.id] ?? []) }
        guard run == railsRun else { return }
        if common.isEmpty { return again(kind, run) }          // no net yet
        shown[kind] = used
        let learned = lessons.filter { $0.0.type == kind.rawValue && $0.0.tmdb != nil }
        let personal = learned.contains { $0.1 > 0.2 } && !(off.contains("you") && off.contains("like"))
        if railsKept[kind] == nil {
            rails = common
            loadingPersonal = personal && !off.contains("you")
        }

        // What takes thinking comes after, into the place kept for it at the top.
        var own: [Rail] = []
        if personal {
            if !off.contains("you"), let r = rail("you", "נראה לנו שאלה יקלעו לטעמך", nil, await rank(.all, kind)) { own.append(r) }
            for (m, _) in learned.filter({ $0.1 > 0.6 }).shuffled().prefix(off.contains("like") ? 0 : 2) {
                let title = "\(vote(for: m) == .liked ? "כי אהבת" : "כי ראית") את \(m.title)"
                if let r = rail("like" + m.id, title, nil, await Self.list("/\(k)/\(m.tmdb ?? 0)/recommendations", kind: k)) { own.append(r) }
            }
        }
        let out = Self.arranged(own + common)
        if cut, let old = railsKept[kind], old.rails.count > out.count { return again(kind, run) }       // the page that is here has more
        railsKept[kind] = (cut ? .distantPast : Date(), now, out)
        keepPage(kind)
        if cut { again(kind, run) }
        guard run == railsRun else { return }
        shown[kind] = used
        rails = out
        loadingPersonal = false
    }

    /// What didn't come in time is asked for again, quietly.
    private func again(_ kind: WatchKind, _ run: Int) {
        loadingPersonal = false
        Task {
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            if run == railsRun { await loadRails(kind) }
        }
    }

    private var hotKept: [WatchKind: (date: Date, items: [Candidate])] = [:]

    /// Titles for one place of the widget, best first. Only the user's own list may hold what was already seen.
    func tonight(_ source: TonightSource) async -> [MediaMatch] {
        let no = hidden
        func clean(_ list: [Candidate]) -> [MediaMatch] {
            var once = no
            return list.filter { once.insert($0.id).inserted }.map(\.match)
        }
        func leading(_ kind: WatchKind) async -> [MediaMatch] {
            var list = await hot(kind)
            if clean(list).count < 6 {              // most of them were seen: the next popular ones
                let floor = kind == .movie ? "vote_count.gte=300" : "vote_count.gte=100&without_genres=10763,10767"
                list += await Self.discover(kind.tmdb, "sort_by=popularity.desc&" + floor)
            }
            return clean(list)
        }
        switch source {
        case .movie: return await leading(.movie)
        case .series: return await leading(.series)
        case .israeliSeries: return clean(await Self.israeli(.series, page: 1))
        case .israeliMovie: return clean(await Self.israeli(.movie, page: 1))
        case .mine: return wantList
        case .you:
            guard lessons.contains(where: { $0.0.tmdb != nil && $0.1 > 0.2 }) else { return [] }
            let a = clean(await rank(.all, .movie)), b = clean(await rank(.all, .series))
            return (0..<max(a.count, b.count)).flatMap { i in [a, b].compactMap { i < $0.count ? $0[i] : nil } }
        }
    }

    /// What the world watches today, in order.
    func hot(_ kind: WatchKind) async -> [Candidate] {
        if let k = hotKept[kind], Date().timeIntervalSince(k.date) < 3 * 3600 { return k.items }
        var all = await Self.list("/trending/\(kind.tmdb)/day", kind: kind.tmdb)
        if !all.isEmpty, all.count < 10 {
            let seen = Set(all.map(\.id))
            all += await Self.list("/trending/\(kind.tmdb)/day?page=2", kind: kind.tmdb).filter { !seen.contains($0.id) }
        }
        let no = Set(entries.filter { $0.vote == .disliked }.map(\.id))
        let list = Array(all.filter { !no.contains($0.id) }.prefix(10))
        if !list.isEmpty { hotKept[kind] = (Date(), list); keepPage(kind) }
        return list
    }

    /// Israeli titles by how well they are known: many votes, still looked up today, not too old, described in Hebrew.
    private static func wishes(_ kind: WatchKind) -> [(String, String)] {
        kind == .movie ? [
            ("אקשן בלי הפסקה", "with_genres=28&without_genres=16&sort_by=popularity.desc&vote_count.gte=800&vote_average.gte=6.4"),
            ("יוצאים להרפתקה", "with_genres=12&sort_by=popularity.desc&vote_count.gte=800&vote_average.gte=6.5"),
            ("נוסטלגיה", "primary_release_date.gte=1985-01-01&primary_release_date.lte=2005-12-31&sort_by=vote_count.desc&vote_average.gte=6.8"),
        ] : [
            ("אקשן בלי הפסקה", "with_genres=10759&without_genres=16,10765&sort_by=popularity.desc&vote_count.gte=200&vote_average.gte=6.8"),
            ("יוצאים להרפתקה", "with_genres=10759,10765&without_genres=16&sort_by=popularity.desc&vote_count.gte=200&vote_average.gte=6.8"),
            ("נוסטלגיה", "first_air_date.gte=1988-01-01&first_air_date.lte=2007-12-31&without_genres=10767,10763&sort_by=vote_count.desc&vote_average.gte=7"),
        ]
    }

    /// Shelves by mood; the page shows three of them a day.
    private static func moods(_ kind: WatchKind) -> [(String, String)] {
        let m = "&sort_by=popularity.desc&vote_count.gte=600&vote_average.gte=6.3"
        let s = "&sort_by=popularity.desc&vote_count.gte=150&vote_average.gte=6.8"
        return kind == .movie ? [
            ("סרט שכל המשפחה תאהב", "with_genres=10751&without_genres=27" + m),
            ("זה באמת קרה", "with_keywords=9672" + m),
            ("השוד המושלם", "with_keywords=10051" + m),
            ("קומדיה רומנטית לערב", "with_genres=35,10749" + m),
            ("לשרוד בכל מחיר", "with_keywords=10349" + m),
            ("קופצים בזמן", "with_keywords=4379" + m),
            ("סוכנים וריגול", "with_keywords=470" + m),
            ("פחות משעה וארבעים", "with_runtime.gte=70&with_runtime.lte=100&without_genres=16,99" + m),
            ("עולם אחרי הסוף", "with_keywords=4565" + m),
            ("מי הרוצח?", "with_genres=9648,53" + m),
            ("ערב אימה", "with_genres=27" + m),
            ("סרט שאפשר לראות עם ההורים", "with_genres=35,18&without_genres=27,53,80&certification_country=US&certification.lte=PG-13" + m),
            ("יקרה או לא יקרה?", "with_genres=10749,18" + m),
            ("צחוק מובטח", "with_genres=35&without_genres=16,10749" + m),
        ] : [
            ("מתחילים ומסיימים בסוף שבוע", "with_type=2" + s),
            ("קומדיות קצרות לפני השינה", "with_genres=35&with_runtime.lte=32&without_genres=16" + s),
            ("מי הרוצח?", "with_genres=80,9648" + s),
            ("עולמות אחרים", "with_genres=10765" + s),
            ("זה באמת קרה", "with_keywords=9672" + s),
            ("סוכנים וריגול", "with_keywords=470" + s),
            ("דרמות שנכנסות ללב", "with_genres=18&without_genres=80,10765,9648,16" + s),
            ("רוצחים סדרתיים", "with_keywords=10714" + s),
            ("משפחה לא בוחרים", "with_genres=35,10751&without_genres=16" + s),
            ("סדרות אמריקאיות", "with_origin_country=US&without_genres=16,10767,10763,10764" + s),
            ("סדרות בריטיות", "with_origin_country=GB&without_genres=16,10767,10763,10764" + s),
            ("יקרה או לא יקרה?", "with_keywords=9840&without_genres=16" + s),
        ]
    }

    /// Begun and not finished, the latest first, and after them what was only opened. With the episode, where it is known.
    func resume(_ kind: WatchKind) -> [(match: MediaMatch, line: String)] {
        let since = Date().addingTimeInterval(-150 * 86400)
        let begun = Watched.shared.entries.values
            .filter { $0.match.type == kind.rawValue && $0.minutes >= 3 && $0.last > since && !RecentTitles.shared.isOff("continue", $0.match, since: $0.last) && (kind == .series || ($0.seen["m"] ?? 0) < 0.88) }
            .sorted { $0.last > $1.last }.map(\.match)
        let done = Set(entries.filter { $0.vote == .disliked || $0.vote == .skip || (kind == .movie && ($0.vote == .seen || ($0.vote == .liked && progress($0.match) == nil))) }.map(\.id)
                       + Watched.shared.entries.filter { kind == .movie && $0.value.finished > 0 && ($0.value.seen["m"] ?? 0) >= 0.88 }.map(\.key))
        var once = Set<String>()
        return (begun + RecentTitles.shared.items.filter { $0.type == kind.rawValue })
            .filter { $0.tmdb != nil && !done.contains($0.id) && once.insert($0.id).inserted }.prefix(20)
            .map { m -> (match: MediaMatch, line: String) in
                let last: Episode? = kind == .series ? Episodes.last(show: m.tmdb ?? 0) : nil
                return (match: m, line: last?.label ?? m.year ?? "")
            }
    }

    /// How much of it was watched: of the film, or of the episode one goes on from.
    func progress(_ m: MediaMatch) -> Double? {
        let part = m.type == "series" ? Episodes.last(show: m.tmdb ?? 0)?.id ?? "" : "m"
        return Watched.shared.entries[m.id]?.seen[part].flatMap { $0 > 0.01 && $0 < 0.97 ? $0 : nil }
    }

    /// Finished on the TV, or marked here as seen, the latest first.
    func watchedLately(_ kind: WatchKind) -> [MediaMatch] {
        let onTV = Watched.shared.entries.values.filter { $0.match.type == kind.rawValue && $0.finished > 0 }.map { ($0.match, $0.last) }
        let marked = entries.filter { $0.match.type == kind.rawValue && [.seen, .liked].contains($0.vote) }.map { ($0.match, $0.date) }
        var once = Set<String>()
        return (onTV + marked).filter { !RecentTitles.shared.isOff("watched", $0.0, since: $0.1) }.sorted { $0.1 > $1.1 }.map(\.0).filter { once.insert($0.id).inserted }.prefix(20).map { $0 }
    }

    /// Films on their way to be watched at home. `date` is the day they come to streaming; empty while nobody announced one.
    nonisolated private static func soonAtHome() async -> [Candidate] {
        func day(_ n: Double) -> String { String(Hub.since(-n, .movie).split(separator: "=").last ?? "") }
        async let told = discover("movie", "region=US&with_release_type=4&release_date.gte=\(day(1))&release_date.lte=\(day(210))&sort_by=popularity.desc")
        async let cinema = discover("movie", "primary_release_date.gte=\(day(-75))&primary_release_date.lte=\(day(210))&sort_by=popularity.desc")
        async let more = discover("movie", "primary_release_date.gte=\(day(-75))&primary_release_date.lte=\(day(210))&sort_by=popularity.desc", page: 2)
        var once = Set<String>()
        let all = await (told + cinema + more).filter { once.insert($0.id).inserted }
        let today = day(0)
        let found = await withTaskGroup(of: (Int, Candidate)?.self) { group in
            for (i, c) in all.enumerated() {
                group.addTask {
                    guard let id = c.match.tmdb, let d = await TMDB.get("/movie/\(id)/release_dates") else { return nil }
                    let home = Novelty.atHome(d)
                    guard !home.out else { return nil }
                    var c = c
                    c.date = home.next.flatMap { $0 > today ? $0 : nil } ?? ""
                    return (i, c)
                }
            }
            var out: [(Int, Candidate)] = []
            for await r in group { if let r { out.append(r) } }
            return out
        }
        // The known days first, the nearest at the head; the rest by how much they are waited for.
        let dated = found.filter { !$0.1.date.isEmpty }.map(\.1).sorted { $0.date < $1.date }
        return Array(dated.prefix(10)) + found.filter { $0.1.date.isEmpty }.sorted { $0.1.popularity > $1.1.popularity }.map(\.1)
    }

    /// What everyone grew up on, dubbed; by popularity alone the shows for toddlers win. One a day.
    /// The two of Mikmak are pictures the owner gave, inside the app.
    private static let dubbedCovers: [WatchKind: [String]] = [
        // שרק, המסע לכוכב המינימיקים, מלך האריות, עידן הקרח, גנוב על הירח, מדגסקר, קונג פו פנדה, מכוניות, אלאדין, הדרקון הראשון שלי, מפלצות בע"מ, משפחת סופר-על
        .movie: ["2Biv1mSzaaxWOqvcnDZn4GcYEAb", "Mikmak-Movie", "wXsQvli6tWqja51pYxXNG1LFIGV", "tyVAGH1vw9JDgxPyTUQPn91nIYc", "2XSeKDmIa2KxaiJy4J9e8FrIZhk", "tPaurpIUskVji5vwV0dhy9pq4Vs", "qdthf9WrRDSaIkGVQGhhJ9pz1hn", "sd4xN5xi8tKRPrJOWwNiZEile7f", "nenJjvfe2Eq8uBMXFJnWj5mw4bi", "59vDC1BuEQvti24OMr0ZvtAK6R1", "c7VbRPlev1bRfKvTxr98erw5T7B", "lxwzY9vNwjDgxWKt3zZ6zcU6rEJ"],
        // בובספוג, קיק באטובסקי, פיניאס ופרב, מיקמק, גרוויטי פולס, בן 10, קסם של הורים, אווטאר, טוטאלי ספייס, הרפתקאות פין וג'ייק, צבי הנינג'ה, סקובי-דו, גאמבול
        .series: ["f3f5OzzYd8m3zN47DAjKs0sbx00", "gzoDeOxJ1mvtoBQdk94l5HzVil2", "5MWFjQ3NuNtNeOE9FdrVLeNMNPs", "Mikmak-Series", "l0XvAI856XdyDYEfr1njztjH7u0", "eIRe2cNOhvwPPtGDjFVEXGaMkVg", "pDT10nmEBz9RYCV0chJLniLfT5D", "kU98MbVVgi72wzceyrEbClZmMFe", "gbmN2y9Dqm6XKEev1kd8GkGLLn", "d8rse1RgMzXwmZvBpDvcG1VUO2Y", "s1Kr1RntP2b8MdUKTYJxNmcVEBP", "tZq2fV8nmbVcjB7jEAh9Trog0P7", "gmO3aezFgDcrhcymhNSJLGZ3CT"],
    ]

    /// Titles the owner asked to meet on the Israeli card, among the ones that lead the Israeli page.
    private static let israeliAsked: [WatchKind: [(id: Int, picture: String)]] = [
        .movie: [(847414, "jgPHXzduoImfEH46FbA8o8eMhgn"), (10580, "A7lbu014Gfr5dhohXP79fg72VkO"), (1568027, "3mWDbDn7piiznyEDysEHMGeJldI")],
        .series: [(97177, "jrUhKORA13PslES38kJRRncqzlH")],
    ]

    /// From the head of the Israeli page, by its own order of what is watched and known here. Another one every day.
    func israeliCover(_ kind: WatchKind) async -> URL? {
        let number = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        let asked = Self.israeliAsked[kind] ?? []
        var paths = await Self.israeli(kind, page: 1).filter { c in c.backdrop != nil && !asked.contains { $0.id == c.match.tmdb } }.prefix(9).compactMap(\.backdrop)
        for (i, a) in asked.enumerated() { paths.insert("/\(a.picture).jpg", at: min(paths.count, i * 4)) }
        guard !paths.isEmpty else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w780\(paths[number % paths.count])")
    }

    /// A picture for every category, each from another title, known ones only, and others tomorrow.
    func covers(_ kind: WatchKind) async -> [String: URL] {
        let number = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 0
        if let k = coversKept[kind], k.day == number { return k.urls }
        var found: [WatchFilter: [Candidate]] = [:]
        await withTaskGroup(of: (WatchFilter, [Candidate]).self) { group in
            for f in WatchFilter.allCases where ![.all, .israeli, .dubbed].contains(f) {
                guard let q = f.queries.first(where: { $0.0 == kind.tmdb })?.1 else { continue }
                group.addTask { (f, await Self.discover(kind.tmdb, q)) }
            }
            for await (f, list) in group { found[f] = list.filter { $0.backdrop != nil } }
        }
        var taken = Set<String>(), urls: [String: URL] = [:]
        func picture(_ path: String) -> URL? { URL(string: "https://image.tmdb.org/t/p/w780\(path)") }
        for f in WatchFilter.allCases {
            if f == .dubbed, let mine = Self.dubbedCovers[kind], !mine.isEmpty {
                let name = mine[number % mine.count]
                urls[f.rawValue] = Bundle.main.url(forResource: name, withExtension: "jpg") ?? picture("/\(name).jpg")
                continue
            }
            guard let list = found[f], !list.isEmpty else { continue }
            let known = f == .fresh ? list : list.filter { $0.votes >= (kind == .movie ? 1500 : 400) && ($0.language == "en" || f == .anime) }
            let from = Array((known.count >= 3 ? known : list).prefix(12)), first = number % from.count
            let turned = from[first...] + from[..<first]
            guard let c = turned.first(where: { !taken.contains($0.id) }) ?? turned.first, let path = c.backdrop else { continue }
            taken.insert(c.id)
            urls[f.rawValue] = picture(path)
        }
        if urls.count > 10 { coversKept[kind] = (number, urls) }
        return urls
    }
    private var coversKept: [WatchKind: (day: Int, urls: [String: URL])] = [:]

    static func genreLine(_ c: Candidate) -> String {
        let names: [Int: String] = [35: "קומדיה", 28: "אקשן", 53: "מתח", 18: "דרמה", 878: "מדע בדיוני", 16: "אנימציה", 27: "אימה", 80: "פשע", 12: "הרפתקאות",
                                    10749: "רומנטי", 14: "פנטזיה", 10751: "משפחה", 9648: "מסתורין", 36: "היסטוריה", 10752: "מלחמה", 99: "דוקומנטרי", 10402: "מוזיקה"]
        var once = Set<Int>()
        return Genre.common(c.genres).filter { once.insert($0).inserted }.compactMap { names[$0] }.prefix(3).joined(separator: " · ")
    }

    /// Finished some time ago, or liked: worth another evening. The longest ago first.
    func again(_ kind: WatchKind) -> [MediaMatch] {
        let old = Watched.shared.entries.values
            .filter { $0.match.type == kind.rawValue && $0.weight >= 0.8 && Date().timeIntervalSince($0.last) > 10 * 86400 && vote(for: $0.match) != .disliked }
            .sorted { $0.last < $1.last }
        return Array(old.prefix(18).map(\.match))
    }

    /// What Israel watches on Netflix, in Netflix's order: today's list where there is a key for it, else this week's.
    nonisolated private static func netflixIsrael(_ kind: WatchKind) async -> [Candidate] {
        let today = await official("netflix", kind)
        if today.count >= 5 { return today }
        return await charted(await IsraelHeat.netflix(kind).enumerated().map { .init(place: $0.offset + 1, name: $0.element, year: nil) }, kind)
    }

    // MARK: hot now, where there is no published ranking

    /// The place of each title among what the whole world looks at today: 0 is the first of a hundred.
    private func trendPlaces(_ kind: WatchKind) async -> [String: Int] {
        if let k = trendKept[kind], Date().timeIntervalSince(k.date) < 3 * 3600 { return k.places }
        if let r = trendRunning[kind] { return await r.value }
        let work = Task { () -> [String: Int] in
            await withTaskGroup(of: (Int, [Candidate]).self) { group in
                for page in 1...5 { group.addTask { (page, await Self.list("/trending/\(kind.tmdb)/day?page=\(page)", kind: kind.tmdb)) } }
                var out: [String: Int] = [:]
                for await (page, items) in group { for (i, c) in items.enumerated() { out[c.id] = (page - 1) * 20 + i } }
                return out
            }
        }
        trendRunning[kind] = work
        let places = await work.value
        trendRunning[kind] = nil
        if !places.isEmpty { trendKept[kind] = (Date(), places) }
        return places
    }
    private var trendKept: [WatchKind: (date: Date, places: [String: Int])] = [:]
    private var trendRunning: [WatchKind: Task<[String: Int], Never>] = [:]

    /// The services' own channels: a new show stands there days before the lists of what is offered know it.
    nonisolated private static let ownNetworks = ["netflix": "213", "disney": "2739", "hbo": "49|3186", "apple": "2552", "prime": "1024",
                                                  "paramount": "4330", "hulu": "453|88", "mgm": "6219|922", "peacock": "3353"]

    /// The ten hottest titles of a service today. TMDB's "popular" alone keeps the great old shows on top for years;
    /// here what is looked at today counts most, then what is on now, and only then how popular it is.
    nonisolated private static func hotNow(_ hub: String, _ offer: String, _ kind: WatchKind) async -> [Candidate] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        func day(_ d: Double) -> String { f.string(from: Date().addingTimeInterval(d * 86400)) }
        let now = kind == .movie
            ? "primary_release_date.gte=\(day(-240))&primary_release_date.lte=\(day(0))&vote_count.gte=10&sort_by=popularity.desc"
            : "air_date.gte=\(day(-30))&air_date.lte=\(day(8))&first_air_date.lte=\(day(0))&without_genres=10763,10767&vote_count.gte=3&sort_by=popularity.desc"
        async let ranks = Taste.shared.trendPlaces(kind)
        async let fresh = twoPages(kind.tmdb, offer + "&" + now)
        async let known = twoPages(kind.tmdb, offer + "&sort_by=popularity.desc&vote_count.gte=20")
        async let own = kind == .series && ownNetworks[hub] != nil ? discover("tv", "with_networks=\(ownNetworks[hub] ?? "")&" + now) : []
        let place = await ranks, new = await fresh + own, old = await known
        let isNew = Set(new.map(\.id))
        var all: [String: Candidate] = [:]
        for c in new + old { all[c.id] = c }
        let most = max(1, all.values.map(\.popularity).max() ?? 1)
        func score(_ c: Candidate) -> Double {
            (place[c.id].map { 3 * (1 - Double($0) / 100) } ?? 0) + (isNew.contains(c.id) ? 1.5 : 0) + (c.popularity / most).squareRoot()
        }
        return all.values.sorted { (score($0), $0.id) > (score($1), $1.id) }.prefix(10).enumerated().map { i, c in
            var c = c
            c.place = i + 1
            return c
        }
    }

    /// The top ten a service publishes itself.
    nonisolated private static func official(_ hub: String, _ kind: WatchKind) async -> [Candidate] {
        guard let chart = await TopCharts.shared.chart(hub, movies: kind == .movie) else { return [] }
        return await withTaskGroup(of: Candidate?.self) { group in
            for e in chart.items {
                group.addTask {
                    guard let d = await TMDB.get("/\(kind.tmdb)/\(e.tmdb)?language=he-IL") else { return nil }
                    var c = Candidate(d, kind: kind.tmdb)
                    c?.place = e.place
                    return c
                }
            }
            var got: [Candidate] = []
            for await c in group { if let c { got.append(c) } }
            return got.sorted { ($0.place ?? 0) < ($1.place ?? 0) }
        }
    }

    private static func inCountry(_ hub: String) -> String { TopCharts.services[hub]?.country == "il" ? " בישראל" : " בארה״ב" }

    /// The titles of a ranking, each with its place. One that isn't found leaves its place empty.
    nonisolated private static func charted(_ names: [IsraelHeat.Charted], _ kind: WatchKind) async -> [Candidate] {
        await withTaskGroup(of: (Int, Candidate?).self) { group in
            for t in names {
                group.addTask {
                    func plain(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
                    let q = t.name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? t.name
                    let found = await list("/search/\(kind.tmdb)?query=\(q)", kind: kind.tmdb)
                    // Several titles share a name: the exact one of the right year, else the one people look up now.
                    let exact = found.filter { plain($0.original) == plain(t.name) }
                    let dated = exact.filter { c in t.year.map { abs((c.match.year.flatMap(Int.init) ?? 0) - $0) <= 1 } ?? false }
                    let from = !dated.isEmpty ? dated : !exact.isEmpty ? exact : Array(found.prefix(8))
                    var best = from.max { $0.popularity < $1.popularity }
                    best?.place = t.place
                    return (t.place, best)
                }
            }
            var got: [Int: Candidate] = [:]
            for await (i, c) in group { got[i] = c }
            var once = Set<String>()
            return got.sorted { $0.key < $1.key }.map(\.value).filter { once.insert($0.id).inserted }
        }
    }

    private static var israeliKept: [WatchKind: (date: Date, items: [Candidate])] = [:]

    private static func israeli(_ kind: WatchKind, page: Int) async -> [Candidate] {
        guard page == 1 else { return await israeliPage(kind, page: page, signs: [:]).met }
        if let k = israeliKept[kind], Date().timeIntervalSince(k.date) < 6 * 3600 { return k.items }
        // The page and its shelves ask together; the work is done once.
        if let running = israeliRunning[kind] { return await running.value }
        let work = Task { await israeliFirst(kind) }
        israeliRunning[kind] = work
        let list = await work.value
        israeliRunning[kind] = nil
        return list
    }

    private static var israeliRunning: [WatchKind: Task<[Candidate], Never>] = [:]

    private static func israeliFirst(_ kind: WatchKind) async -> [Candidate] {
        let all = await israeliPage(kind, page: 1, signs: await IsraelHeat.signs(kind))
        var list = all.met
        if kind == .series {
            let facts = await showFacts(Array(all.wide.prefix(150)))
            // What is on the air these weeks and widely watched leads the page.
            func warmth(_ c: Candidate) -> Double { (all.heat[c.id] ?? 0) + (IsraelHeat.familiarity(israelNames(c), .series) ?? 0) * 0.4 }
            let hot = all.wide.filter { (all.heat[$0.id] ?? 0) >= 3 && facts[$0.id]?.onAir == true }.sorted { warmth($0) > warmth($1) }.prefix(10)
            let first = Set(hot.map(\.id))
            list = Array(hot) + list.filter { !first.contains($0.id) }
            israelRails = channels(all.wide, all.heat, facts)
            israelPool = (all.wide, all.heat, facts)
        }
        if !list.isEmpty { israeliKept[kind] = (Date(), list) }
        return list
    }

    private static var israelRails: [Rail] = []
    private static var israelPool: (wide: [Candidate], heat: [String: Double], facts: [String: ShowFacts]) = ([], [:], [:])
    private static var yearsKept: [WatchKind: (date: Date, rails: [Rail])] = [:]

    /// The shelves of the Israeli series page. Each is a list of its own, so a title may stand in more than one.
    func israeliShelves() async -> [Rail] {
        _ = await Self.israeli(.series, page: 1)
        var out = Self.israelRails + (await Self.years(.series))
        let grew = await nostalgia(.series), mine = Set(grew.map(\.id))
        if grew.count >= 4 { out.append(Rail(id: "ilnostalgia", title: "נוסטלגיה", items: grew)) }
        let old = await israeliClassics().filter { !mine.contains($0.id) }
        if old.count >= 4 { out.append(Rail(id: "ilclassic", title: "קלאסיקות שכולם מכירים", items: Array(old.prefix(18)))) }
        return out
    }

    /// The shelves of the Israeli films, year after year.
    func israeliFilmYears() async -> [Rail] {
        let grew = await nostalgia(.movie)
        return (await Self.years(.movie)) + (grew.count >= 4 ? [Rail(id: "ilnostalgiafilms", title: "נוסטלגיה", items: grew)] : [])
    }

    /// Israeli titles of the years up to 2008, by a fixed list.
    private func nostalgia(_ kind: WatchKind) async -> [Candidate] {
        if let k = nostalgiaKept[kind] { return k }
        let items = await Self.found(IsraelHeat.nostalgia(kind), kind.tmdb) { $0.isIsraeli && ($0.match.year.flatMap(Int.init) ?? 9999) <= 2008 }
        if !items.isEmpty { nostalgiaKept[kind] = items }
        return items
    }
    private var nostalgiaKept: [WatchKind: [Candidate]] = [:]

    /// A shelf for each year: series, this one and the two before; films, down to 2020. A new year adds itself once it has enough.
    private static func years(_ kind: WatchKind) async -> [Rail] {
        if let k = yearsKept[kind], Date().timeIntervalSince(k.date) < 12 * 3600 { return k.rails }
        let now = Calendar.current.component(.year, from: Date())
        let sales = kind == .movie ? await IsraelHeat.sales() : []
        let pool = israelPool
        var rails: [Int: Rail] = [:]
        let first = kind == .movie ? 2020 : now - 2
        await withTaskGroup(of: (Int, [Candidate]).self) { group in
            for y in first...now {
                group.addTask {
                    let big = await IsraelHeat.yearly(kind, y, sales: sales)
                    var all: [String: Candidate] = [:]
                    if kind == .series {
                        for c in pool.wide where pool.facts[c.id]?.years.contains(y) == true { all[c.id] = c }
                    } else {
                        // Those many voted for, beside the ones known by tickets.
                        for c in await discover("movie", "with_origin_country=IL&with_original_language=he&primary_release_year=\(y)&vote_count.gte=8&sort_by=vote_count.desc") {
                            all[c.id] = c
                        }
                    }
                    let have = Set(all.values.flatMap(israelNames))
                    await withTaskGroup(of: Candidate?.self) { inner in
                        for name in big.keys where !have.contains(name) {
                            inner.addTask {
                                if kind == .series, let id = IsraelHeat.known[name], let d = await TMDB.get("/tv/\(id)?language=he-IL") { return Candidate(d, kind: "tv") }
                                let q = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? name
                                return await list("/search/\(kind.tmdb)?query=\(q)", kind: kind.tmdb).filter { c in
                                    guard c.isIsraeli, israelNames(c).contains(name) else { return false }
                                    let from = c.match.year.flatMap(Int.init) ?? y
                                    return kind == .movie ? abs(from - y) <= 1 : from <= y
                                }.max { ($0.match.year ?? "") < ($1.match.year ?? "") }
                            }
                        }
                        for await c in inner { if let c { all[c.id] = c } }
                    }
                    func rank(_ c: Candidate) -> Double {
                        let names = israelNames(c)
                        var r = names.compactMap { big[$0] }.max() ?? 0
                        r += 0.5 * (IsraelHeat.familiarity(names, kind) ?? 0) + 0.4 * log(1 + Double(c.votes))
                        if y == now { r += 0.5 * (pool.heat[c.id] ?? 0) }
                        return r
                    }
                    return (y, Array(all.values.filter { rank($0) >= 2 }.sorted { rank($0) > rank($1) }.prefix(18)))
                }
            }
            for await (y, items) in group where items.count >= 3 {
                let what = kind == .movie ? "הסרטים הפופולריים" : "הסדרות הפופולריות"
                rails[y] = Rail(id: "il\(kind.rawValue)\(y)", title: "\(what) של \(y)", items: items)
            }
        }
        let out = rails.sorted { $0.key > $1.key }.map(\.value)
        if !out.isEmpty { yearsKept[kind] = (Date(), out) }
        return out
    }

    nonisolated private static func israelNames(_ c: Candidate) -> [String] { [IsraelHeat.key(c.match.title), IsraelHeat.key(c.original)] }

    private static func channels(_ pool: [Candidate], _ heat: [String: Double], _ facts: [String: ShowFacts]) -> [Rail] {
        func names(_ c: Candidate) -> [String] { israelNames(c) }
        func score(_ c: Candidate) -> Double {
            (heat[c.id] ?? 0) + (IsraelHeat.familiarity(names(c), .series) ?? 0) * 0.5 + (facts[c.id]?.onAir == true ? 1.5 : 0) + 0.3 * log(1 + Double(c.votes))
        }
        var out: [Rail] = []
        for (id, title, number, marks) in [("il12", "הכי נצפות בקשת 12", "12", ["keshet", "קשת"]), ("il13", "הכי נצפות ברשת 13", "13", ["reshet", "רשת"]),
                                           ("il11", "הכי נצפות בכאן 11", "11", ["kan 11", "kan11", "כאן"])] {
            func net(_ c: Candidate) -> ShowFacts.Net? {
                facts[c.id]?.networks.first { n in marks.contains { n.name.lowercased().hasPrefix($0) } }
            }
            let items = pool.filter { net($0) != nil }.sorted { score($0) > score($1) }.prefix(15)
            guard items.count >= 4 else { continue }
            let logo = items.compactMap { net($0)?.logo }.first.flatMap { URL(string: "https://image.tmdb.org/t/p/w300\($0)") }
            out.append(Rail(id: id, title: title, logo: logo, items: Array(items), badge: number))
        }
        return out
    }

    /// Channel and dates of a show. They change slowly, so they are kept on the phone for a day.
    struct ShowFacts: Codable {
        struct Net: Codable { let name: String; let logo: String? }
        var networks: [Net]
        var last: String?
        var next: Bool
        var years: [Int]
        var date: Date

        /// An episode is coming, or one was shown in the past six weeks.
        var onAir: Bool {
            if next { return true }
            guard let last else { return false }
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd"
            return f.date(from: last).map { Date().timeIntervalSince($0) < 42 * 86400 } ?? false
        }
    }

    private static let showsFile = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("israelShows.json")

    private static func showFacts(_ list: [Candidate]) async -> [String: ShowFacts] {
        var out = ((try? Data(contentsOf: showsFile)).flatMap { try? JSONDecoder().decode([String: ShowFacts].self, from: $0) } ?? [:])
            .filter { Date().timeIntervalSince($0.value.date) < 26 * 3600 }
        let missing = list.filter { out[$0.id] == nil }
        await withTaskGroup(of: (String, ShowFacts?).self) { group in
            for c in missing {
                guard let id = c.match.tmdb else { continue }
                let key = c.id
                group.addTask {
                    guard let d = await TMDB.get("/tv/\(id)?language=he-IL") else { return (key, nil) }
                    let nets = (d["networks"] as? [[String: Any]] ?? []).compactMap { n in
                        (n["name"] as? String).map { ShowFacts.Net(name: $0, logo: n["logo_path"] as? String) }
                    }
                    let dates = (d["seasons"] as? [[String: Any]] ?? []).compactMap { $0["air_date"] as? String }
                        + [d["first_air_date"] as? String, d["last_air_date"] as? String].compactMap { $0 }
                    return (key, ShowFacts(networks: nets, last: d["last_air_date"] as? String, next: d["next_episode_to_air"] is [String: Any],
                                           years: Array(Set(dates.compactMap { Int($0.prefix(4)) })), date: Date()))
                }
            }
            for await (key, f) in group { if let f { out[key] = f } }
        }
        if !missing.isEmpty, let d = try? JSONEncoder().encode(out) { try? d.write(to: showsFile, options: .atomic) }
        return out
    }

    nonisolated private static func israeliPage(_ kind: WatchKind, page: Int, signs: [String: IsraelHeat.Sign]) async -> (met: [Candidate], wide: [Candidate], heat: [String: Double]) {
        let pages = page == 1 ? [1, 2] : [page + 1]
        var all: [String: Candidate] = [:]
        await withTaskGroup(of: [Candidate].self) { group in
            for q in [WatchFilter.israeliKnown, WatchFilter.israeliHot] {
                for n in pages { group.addTask { await discover(kind.tmdb, q, page: n) } }
            }
            // This year's films and last year's: hardly anyone voted for them yet.
            if kind == .movie && page == 1 {
                let from = Calendar.current.component(.year, from: Date()) - 1
                for n in 1...3 {
                    group.addTask {
                        await discover("movie", "with_origin_country=IL&with_original_language=he&with_runtime.gte=65&primary_release_date.gte=\(from)-01-01&sort_by=popularity.desc", page: n)
                    }
                }
            }
            for await list in group { for c in list { all[c.id] = c } }
        }
        func names(_ c: Candidate) -> [String] { [IsraelHeat.key(c.match.title), IsraelHeat.key(c.original)] }
        var heat: [String: Double] = [:]            // by title id
        for c in all.values { heat[c.id] = names(c).compactMap { signs[$0]?.weight }.max() }
        // Hot in Israel but missing from the lists: look it up, by its number when known, else by name.
        let have = Set(all.values.flatMap(names))
        let missing = signs.filter { $0.value.sure && !have.contains($0.key) }.sorted { $0.value.weight > $1.value.weight }.prefix(120)
        await withTaskGroup(of: (Candidate, Double)?.self) { group in
            for (name, sign) in missing {
                group.addTask {
                    if kind == .series, let id = IsraelHeat.known[name],
                       let d = await TMDB.get("/tv/\(id)?language=he-IL"), let c = Candidate(d, kind: "tv") { return (c, sign.weight) }
                    let q = name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? name
                    let found = await list("/search/\(kind.tmdb)?query=\(q)", kind: kind.tmdb)
                        .filter { $0.isIsraeli && (IsraelHeat.key($0.match.title) == name || IsraelHeat.key($0.original) == name) }
                        .max { ($0.match.year ?? "") < ($1.match.year ?? "") }          // of two with one name, the newer
                    return found.map { ($0, sign.weight) }
                }
            }
            for await r in group { if let (c, w) = r { all[c.id] = c; heat[c.id] = max(heat[c.id] ?? 0, w) } }
        }
        // News and talk shows are named in the ratings too.
        all = all.filter { !$0.value.genres.contains(10763) && !$0.value.genres.contains(10767) }
        if page == 1 {
            let read = await IsraelHeat.interest(all.values.flatMap { [$0.match.title, $0.original] }, kind)
            for c in all.values { heat[c.id] = (heat[c.id] ?? 0) + (names(c).compactMap { read[$0] }.max() ?? 0) }
        }
        let year = Calendar.current.component(.year, from: Date())
        func familiar(_ c: Candidate) -> Double? { IsraelHeat.familiarity(names(c), kind) }
        func score(_ c: Candidate) -> Double {
            let age = Double(max(0, year - (c.match.year.flatMap(Int.init) ?? 1990)))
            var s = (heat[c.id] ?? 0) + (familiar(c) ?? 0)
            s += 0.5 * log(1 + Double(c.votes)) + 0.4 * log(1 + c.popularity)
            s -= (kind == .movie ? 0.12 : 0.08) * min(age, 30)
            // Reality, documentaries and children's shows are not what one looks for here, unless the country watches them now.
            if (heat[c.id] ?? 0) < 3, c.genres.contains(where: { $0 == 10764 || $0 == 99 || $0 == 10762 }) { s -= 3 }
            return s
        }
        let sorted = all.values.sorted { score($0) > score($1) }
        guard page == 1 else { return (sorted.filter { $0.votes >= 10 }, [], heat) }
        // Strangers stay out: well known to all, watched and read about now, or voted for by many.
        let met = sorted.filter { familiar($0) != nil || (heat[$0.id] ?? 0) >= 3.5 || $0.votes >= 40 }
        let wide = sorted.filter { familiar($0) != nil || (heat[$0.id] ?? 0) >= 0.8 || $0.votes >= 20 }
        guard kind == .movie else { return (met, wide, heat) }
        // Of the films, up to six real hits of these two years come first.
        let lead = Array(met.filter { c in (c.match.year.flatMap(Int.init) ?? 0) >= year - 1 && (heat[c.id] ?? 0) >= 4 }.prefix(6))
        let led = Set(lead.map(\.id))
        return (lead + met.filter { !led.contains($0.id) }, wide, heat)
    }

    /// Older Israeli series that everyone knows, best known first.
    func israeliClassics() async -> [Candidate] {
        let year = Calendar.current.component(.year, from: Date())
        func place(_ c: Candidate) -> Double {
            IsraelHeat.familiarity([IsraelHeat.key(c.match.title), IsraelHeat.key(c.original)], .series) ?? 0
        }
        return await Self.israeli(.series, page: 1)
            .filter { place($0) > 0 && ($0.match.year.flatMap(Int.init) ?? year) <= year - 6 }
            .sorted { place($0) > place($1) }
    }

    /// The films Israelis look up this week.
    nonisolated private static func lookedUp() async -> [Candidate] {
        let year = Calendar.current.component(.year, from: Date())
        return await found(await IsraelHeat.lookedUp(), "movie") { ($0.match.year.flatMap(Int.init) ?? 0) >= year - 2 }
    }

    /// Titles by their Hebrew name, else by the English one, in the order of the list.
    nonisolated private static func found(_ names: [IsraelHeat.Listed], _ kind: String,
                                          where fits: @escaping @Sendable (Candidate) -> Bool) async -> [Candidate] {
        await withTaskGroup(of: (Int, Candidate?).self) { group in
            for (i, t) in names.enumerated() {
                group.addTask {
                    let he = IsraelHeat.key(t.hebrew), en = IsraelHeat.key(t.english).lowercased()
                    func search(_ s: String) async -> [Candidate] {
                        guard !s.isEmpty else { return [] }
                        let q = s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s
                        return await list("/search/\(kind)?query=\(q)", kind: kind).filter(fits)
                    }
                    if let c = await search(t.hebrew).first(where: { IsraelHeat.key($0.match.title) == he || IsraelHeat.key($0.original) == he }) { return (i, c) }
                    let more = await search(t.english)
                    return (i, more.first { IsraelHeat.key($0.original).lowercased() == en } ?? more.first)
                }
            }
            var got: [Int: Candidate] = [:]
            for await (i, c) in group { got[i] = c }
            var once = Set<String>()
            return got.sorted { $0.key < $1.key }.map(\.value).filter { once.insert($0.id).inserted }
        }
    }

    private var dubbedKept: [WatchKind: (date: Date, items: [Candidate])] = [:]

    /// The shows for toddlers carry their own rating in America, TV-Y. A few old cartoons have it too, and those stay.
    nonisolated private static func grown(_ list: [Candidate]) async -> [Candidate] {
        let stay: Set<Int> = [2429, 4413, 6616, 2831, 66837, 67175], leave: Set<Int> = [64198]
        let names = "paw patrol|peppa pig|baby shark|cocomelon|teletubbies|thomas (&|and) friends|bluey|pj masks|blippi|masha and"
        let small = await withTaskGroup(of: String?.self) { group in
            for c in list {
                group.addTask {
                    if c.original.range(of: names, options: [.regularExpression, .caseInsensitive]) != nil { return c.id }
                    guard c.match.type == "series", let id = c.match.tmdb, !stay.contains(id) else { return nil }
                    if leave.contains(id) { return c.id }
                    let all = await TMDB.get("/tv/\(id)/content_ratings")?["results"] as? [[String: Any]] ?? []
                    return all.contains { $0["iso_3166_1"] as? String == "US" && $0["rating"] as? String == "TV-Y" } ? c.id : nil
                }
            }
            var out = Set<String>()
            for await id in group { if let id { out.insert(id) } }
            return out
        }
        return list.filter { !small.contains($0.id) }
    }

    /// Titles known to be dubbed, those people look up most now first.
    private func dubbed(_ kind: WatchKind) async -> [Candidate] {
        if let k = dubbedKept[kind], Date().timeIntervalSince(k.date) < 24 * 3600 { return k.items }
        let names = Array(await IsraelHeat.dubbed(kind).prefix(110))
        let items = await Self.grown(await Self.found(names, kind.tmdb) { !$0.isIsraeli && ($0.genres.contains(16) || $0.genres.contains(10751) || $0.genres.contains(10762)) })
            .sorted { $0.popularity > $1.popularity }
        if !items.isEmpty { dubbedKept[kind] = (Date(), items) }
        // The sites didn't answer: the usual studios, rather than an empty page.
        guard items.isEmpty, let q = WatchFilter.dubbed.queries.first(where: { $0.0 == kind.tmdb })?.1 else { return items }
        return await Self.grown(await Self.discover(kind.tmdb, q))
    }

    private var dubbedRails: [WatchKind: (date: Date, rails: [Rail])] = [:]

    /// The shelves of the dubbed ones: the best known, the new ones, then year by year, and further back by decades.
    /// Those known to be dubbed, and beside them the studios and channels whose titles usually are.
    func dubbedShelves(_ kind: WatchKind) async -> [Rail] {
        if let k = dubbedRails[kind], Date().timeIntervalSince(k.date) < 12 * 3600 { return k.rails }
        let now = Calendar.current.component(.year, from: Date()), field = kind == .movie ? "primary_release_date" : "first_air_date"
        var spans: [(title: String, from: Int, to: Int)] = (0..<4).map { ("\(now - $0)", now - $0, now - $0) }
        let edge = now - 4
        if edge >= 2020 { spans.append((edge == 2020 ? "2020" : "2020 עד \(edge)", 2020, edge)) }
        spans += [("שנות ה-2010", 2010, min(2019, edge)), ("שנות ה-2000", 2000, 2009), ("שנות ה-90", 1990, 1999), ("הקלאסיקות של פעם", 1900, 1989)]
        let studios = kind == .movie ? "with_genres=16&with_companies=3|6125|521|6704|2251|9383" : "with_genres=16&with_networks=54|13|44|56"
        let known = await dubbed(kind)
        let lists = await withTaskGroup(of: (Int, [Candidate]).self) { group in
            for (i, s) in spans.enumerated() {
                group.addTask {
                    // Few have voted for the newest so far.
                    let votes = s.from >= now - 1 ? 5 : kind == .movie ? 150 : 25
                    let q = "\(studios)&\(field).gte=\(s.from)-01-01&\(field).lte=\(s.to)-12-31&vote_count.gte=\(votes)&sort_by=vote_count.desc"
                    return (i, await Self.grown(await Self.discover(kind.tmdb, q)))
                }
            }
            var out: [Int: [Candidate]] = [:]
            for await (i, l) in group { out[i] = l }
            return out
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let today = f.string(from: Date()), recent = f.string(from: Date().addingTimeInterval(-400 * 86400))
        let no = Set(entries.filter { $0.vote == .disliked }.map(\.id))
        func one(_ l: [Candidate]) -> [Candidate] {
            var once = Set<String>()
            return l.filter { !no.contains($0.id) && !$0.date.isEmpty && $0.date <= today && once.insert($0.id).inserted }
        }
        let all = one(known + lists.sorted { $0.key < $1.key }.flatMap(\.value))
        var rails = [Rail(id: "dubtop", title: "הכי פופולריים", items: Array(all.sorted { $0.votes > $1.votes }.prefix(20))),
                     Rail(id: "dubnew", title: "חדשים", items: Array(all.filter { $0.date >= recent }.sorted { $0.date > $1.date }.prefix(20)))]
        for s in spans {
            let mine = all.filter { c in Int(c.date.prefix(4)).map { $0 >= s.from && $0 <= s.to } ?? false }
            rails.append(Rail(id: "dub\(s.from)", title: s.title, items: Array(mine.sorted { $0.votes > $1.votes }.prefix(24))))
        }
        rails = rails.filter { $0.items.count >= 4 }
        // Not kept when the net was gone in the middle.
        if rails.count >= 5 { dubbedRails[kind] = (Date(), rails) }
        return rails
    }

    private var boxKept: (date: Date, items: [Candidate])?

    /// The Israeli films of this century that sold the most tickets, most first.
    func boxOffice() async -> [Candidate] {
        if let k = boxKept, Date().timeIntervalSince(k.date) < 24 * 3600 { return k.items }
        let sales = Array(await IsraelHeat.sales().filter { $0.year >= 2000 }.prefix(36))
        var got: [Int: Candidate] = [:]
        await withTaskGroup(of: (Int, Candidate?).self) { group in
            for (i, s) in sales.enumerated() {
                group.addTask {
                    let q = s.name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s.name
                    let name = IsraelHeat.key(s.name)
                    // By name and year: several old films share a name with a newer one.
                    let found = await Self.list("/search/movie?query=\(q)", kind: "movie").first {
                        $0.isIsraeli && abs(($0.match.year.flatMap(Int.init) ?? 0) - s.year) <= 1
                            && (IsraelHeat.key($0.match.title) == name || IsraelHeat.key($0.original) == name)
                    }
                    return (i, found)
                }
            }
            for await (i, c) in group { got[i] = c }
        }
        let items = got.sorted { $0.key < $1.key }.map(\.value)
        if !items.isEmpty { boxKept = (Date(), items) }
        return items
    }

    /// One category, page after page, most popular first. Only what you disliked stays out.
    func category(_ filter: WatchFilter, _ kind: WatchKind, page: Int) async -> [Candidate] {
        var out: [Candidate] = []
        if filter == .israeli {
            out = await Self.israeli(kind, page: page)
        } else if filter == .dubbed && page == 1 {
            out = await dubbed(kind)
        } else {
            let n = filter == .dubbed ? page - 1 : page
            for (k, q) in filter.queries where k == kind.tmdb { out += await Self.discover(k, q, page: n) }
            if filter == .dubbed { out = await Self.grown(out) }
        }
        let no = Set(entries.filter { $0.vote == .disliked }.map(\.id))
        return out.filter { !no.contains($0.id) }
    }

    /// Endless "more" list under the rails.
    func more(_ kind: WatchKind, page: Int) async -> [Candidate] {
        let q = kind == .movie ? "sort_by=popularity.desc&vote_count.gte=700&vote_average.gte=6.3"
                               : "sort_by=popularity.desc&vote_count.gte=300&vote_average.gte=7"
        let list = await Self.discover(kind.tmdb, q, page: page)
        let skip = hidden.union(shown[kind] ?? [])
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
