import Foundation
import AppIntents

struct LibItem: Codable, Hashable {
    let title: String
    let link: String      // nuvio://tmdb/movie/123
}

/// Titles Siri can recognise in one sentence ("תפעילי דדפול 2 בטלוויזיה").
/// Built from: your own list, your Trakt history/watchlist, and well-known
/// movies & series from TMDB – in Hebrew and in English.
@MainActor
final class MovieLibrary: ObservableObject {
    static let shared = MovieLibrary()
    @Published private(set) var items: [LibItem] = []
    @Published private(set) var favorites: [LibItem] = []
    @Published private(set) var building = false

    /// Apple allows ~1000 trigger phrases per language in total; with 2 movie
    /// phrasings that means at most ~450 titles.
    static let maxEntities = 450

    private var store: Store { Store.shared }
    private var fileURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("siri-library.json")
    }
    private var favURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("siri-favorites.json")
    }

    init() {
        items = (try? JSONDecoder().decode([LibItem].self, from: Data(contentsOf: fileURL))) ?? []
        favorites = (try? JSONDecoder().decode([LibItem].self, from: Data(contentsOf: favURL))) ?? []
    }

    var all: [LibItem] {
        var seen = Set<LibItem>()
        return (favorites + items).filter { seen.insert($0).inserted }.prefix(Self.maxEntities).map { $0 }
    }

    func addFavorite(_ m: MediaMatch) {
        let it = LibItem(title: m.title, link: m.nuvioLink)
        guard !favorites.contains(it) else { return }
        favorites.insert(it, at: 0)
        try? JSONEncoder().encode(favorites).write(to: favURL)
        RemoteShortcuts.updateAppShortcutParameters()
    }

    func isFavorite(_ m: MediaMatch) -> Bool { favorites.contains(LibItem(title: m.title, link: m.nuvioLink)) }

    func refreshIfNeeded() {
        let last = UserDefaults.standard.object(forKey: "libraryBuilt") as? Date
        let builtWithTMDB = UserDefaults.standard.bool(forKey: "libraryTMDB")
        if items.isEmpty || (!builtWithTMDB && !store.tmdbKey.isEmpty)
            || last.map({ Date().timeIntervalSince($0) > 86400 * 3 }) ?? true {
            Task { await rebuild() }
        } else {
            RemoteShortcuts.updateAppShortcutParameters()
        }
    }

    func rebuild() async {
        guard !building else { return }
        building = true
        defer { building = false }
        var out: [LibItem] = []

        // 1) Trakt: what you watch / want to watch.
        out += await traktItems()

        // 2) TMDB: trending, popular, most-voted ever – Hebrew + English names.
        if !store.tmdbKey.isEmpty {
            let lists: [(String, String, Int)] = [
                ("/trending/movie/week", "movie", 3),
                ("/trending/tv/week", "series", 2),
                ("/movie/popular", "movie", 3),
                ("/tv/popular", "series", 2),
                ("/discover/movie?sort_by=vote_count.desc", "movie", 10),
                ("/discover/tv?sort_by=vote_count.desc", "series", 4),
            ]
            for (path, type, pages) in lists {
                for page in 1...pages {
                    out += await tmdbList(path, type: type, page: page)
                    try? await Task.sleep(nanoseconds: 250_000_000)   // be gentle with TMDB
                }
            }
        }

        var seen = Set<LibItem>()
        items = out.filter { seen.insert($0).inserted }
        try? JSONEncoder().encode(items).write(to: fileURL)
        UserDefaults.standard.set(Date(), forKey: "libraryBuilt")
        UserDefaults.standard.set(!store.tmdbKey.isEmpty, forKey: "libraryTMDB")
        RemoteShortcuts.updateAppShortcutParameters()
    }

    private func tmdbList(_ path: String, type: String, page: Int) async -> [LibItem] {
        var out: [LibItem] = []
        for lang in ["he-IL", "en-US"] {
            let sep = path.contains("?") ? "&" : "?"
            guard let j = await TMDB.get(path + sep + "page=\(page)&language=\(lang)"),
                  let results = j["results"] as? [[String: Any]] else { continue }
            for r in results {
                guard let id = r["id"] as? Int,
                      let t = (r["title"] as? String) ?? (r["name"] as? String), !t.isEmpty else { continue }
                out.append(LibItem(title: t, link: "nuvio://tmdb/\(type)/\(id)"))
            }
        }
        return out
    }

    private func traktItems() async -> [LibItem] {
        guard !store.traktAccess.isEmpty else { return [] }
        var out: [LibItem] = []
        let paths = ["/sync/watchlist/movies", "/sync/watchlist/shows",
                     "/sync/history/movies?limit=150", "/sync/history/shows?limit=150"]
        for p in paths {
            guard let arr = await Trakt.getArray(p) else { continue }
            for o in arr {
                for (key, type) in [("movie", "movie"), ("show", "series")] {
                    guard let m = o[key] as? [String: Any], let t = m["title"] as? String,
                          let ids = m["ids"] as? [String: Any] else { continue }
                    if let tmdb = ids["tmdb"] as? Int {
                        out.append(LibItem(title: t, link: "nuvio://tmdb/\(type)/\(tmdb)"))
                        if !store.tmdbKey.isEmpty, out.count < 120,
                           let he = await TMDB.get("/\(type == "movie" ? "movie" : "tv")/\(tmdb)?language=he-IL"),
                           let ht = (he["title"] as? String) ?? (he["name"] as? String), ht != t {
                            out.append(LibItem(title: ht, link: "nuvio://tmdb/\(type)/\(tmdb)"))
                        }
                    } else if let imdb = ids["imdb"] as? String {
                        out.append(LibItem(title: t, link: "nuvio://\(type)/\(imdb)"))
                    }
                }
            }
        }
        return out
    }
}

/// Small TMDB helper (API key or read-access token).
enum TMDB {
    static func get(_ pathAndQuery: String) async -> [String: Any]? {
        let key = Store.shared.tmdbKey.trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { return nil }
        let bearer = key.count > 40
        var s = "https://api.themoviedb.org/3" + pathAndQuery
        if !bearer { s += (pathAndQuery.contains("?") ? "&" : "?") + "api_key=" + key }
        guard let url = URL(string: s) else { return nil }
        var r = URLRequest(url: url, timeoutInterval: 12)
        if bearer { r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        // A page with many shelves asks for a lot at once. Whoever is told to wait, or lost the net for a moment, asks again.
        for pause in [0.7, 1.8, 0] {
            let answer = try? await URLSession.shared.data(for: r), code = (answer?.1 as? HTTPURLResponse)?.statusCode ?? 0
            if code == 200, let d = answer?.0 { return try? JSONSerialization.jsonObject(with: d) as? [String: Any] }
            guard pause > 0, code == 0 || code == 429 || code >= 500, !Task.isCancelled else { return nil }
            try? await Task.sleep(nanoseconds: UInt64((pause + Double.random(in: 0...0.5)) * 1_000_000_000))
        }
        return nil
    }
}

// MARK: - Siri entity

struct MovieEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "סרט או סדרה"
    static var defaultQuery = MovieQuery()

    /// "link|title" – self-contained, so any id can be turned back into an entity.
    let id: String
    var title: String { String(id.split(separator: "|", maxSplits: 1).last ?? "") }
    var link: String { String(id.split(separator: "|", maxSplits: 1).first ?? "") }

    init(_ item: LibItem) { id = item.link + "|" + item.title }
    init(id: String) { self.id = id }

    var displayRepresentation: DisplayRepresentation {
        let alt = Self.spokenNumbers(title)
        if alt != title {
            return DisplayRepresentation(title: "\(title)", synonyms: ["\(alt)"])
        }
        return DisplayRepresentation(title: "\(title)")
    }

    /// "דדפול 2" → "דדפול שתיים" (how it is said out loud).
    static func spokenNumbers(_ s: String) -> String {
        let words = ["1": "אחת", "2": "שתיים", "3": "שלוש", "4": "ארבע", "5": "חמש",
                     "6": "שש", "7": "שבע", "8": "שמונה", "9": "תשע"]
        return s.split(separator: " ").map { w in words[String(w)] ?? String(w) }.joined(separator: " ")
    }
}

struct MovieQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [MovieEntity] {
        identifiers.map { MovieEntity(id: $0) }
    }

    func suggestedEntities() async throws -> [MovieEntity] {
        await MovieLibrary.shared.all.map(MovieEntity.init)
    }

    /// Anything not in the list: live search.
    func entities(matching string: String) async throws -> [MovieEntity] {
        let lib = await MovieLibrary.shared.all
        let local = lib.filter { $0.title.localizedCaseInsensitiveContains(string) }
        if !local.isEmpty { return local.map(MovieEntity.init) }
        let found = await MediaLauncher.search(string)
        return found.prefix(10).map { MovieEntity(LibItem(title: $0.title, link: $0.nuvioLink)) }
    }
}

/// "היי סירי, תפעילי דדפול 2 בטלוויזיה"
struct PlayTitleIntent: AppIntent {
    static var title: LocalizedStringResource = "הפעל ב-Nuvio"
    static var description = IntentDescription("מפעיל סרט או סדרה ב-Nuvio בטלוויזיה")
    static var openAppWhenRun = false

    @Parameter(title: "סרט או סדרה")
    var movie: MovieEntity

    static var parameterSummary: some ParameterSummary {
        Summary("הפעל את \(\.$movie) ב-Nuvio")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard await MediaLauncher.ensureConnected() else {
            return .result(dialog: "השלט לא מצליח להתחבר לטלוויזיה")
        }
        MediaLauncher.playInBackground(link: movie.link)
        return .result(dialog: IntentDialog(stringLiteral: "מפעיל את \(movie.title)"))
    }
}
