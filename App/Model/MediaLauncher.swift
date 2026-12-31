import Foundation
import UIKit

struct MediaMatch: Identifiable, Hashable, Codable {
    var id: String { "\(type):\(tmdb.map(String.init) ?? imdb ?? title)" }
    let title: String
    let year: String?
    let type: String          // movie / series
    let tmdb: Int?
    let imdb: String?
    let poster: URL?
    let overview: String?
    var logo: URL? = nil

    /// Nuvio deep link that opens this title's page.
    var nuvioLink: String {
        if let tmdb { return "nuvio://tmdb/\(type)/\(tmdb)" }
        return "nuvio://\(type)/\(imdb ?? "")"
    }
}

/// Finds a movie/series by name (Hebrew or English) and plays it in Nuvio on the TV.
@MainActor
enum MediaLauncher {
    private static var store: Store { Store.shared }

    // MARK: search

    /// Siri writes numbers as words ("אסקימו לימון חמש") – turn them into digits.
    static func normalizeSpoken(_ text: String) -> String {
        let numbers: [String: String] = [
            "אחת": "1", "אחד": "1", "שתיים": "2", "שתים": "2", "שניים": "2", "שנים": "2",
            "שלוש": "3", "שלושה": "3", "ארבע": "4", "ארבעה": "4", "חמש": "5", "חמישה": "5",
            "שש": "6", "שישה": "6", "שבע": "7", "שבעה": "7", "שמונה": "8", "תשע": "9", "תשעה": "9",
            "עשר": "10", "עשרה": "10", "אחת עשרה": "11",
            "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6",
            "seven": "7", "eight": "8", "nine": "9", "ten": "10",
        ]
        let words = text.split(separator: " ").map(String.init)
        var out: [String] = []
        for w in words {
            if w == "חלק" || w.lowercased() == "part" { continue }       // "חלק חמש" → "5"
            out.append(numbers[w.lowercased()] ?? w)
        }
        return out.joined(separator: " ")
    }

    /// Results that contain all the numbers of the query (and more of its words) come first.
    private static func rank(_ results: [MediaMatch], for query: String) -> [MediaMatch] {
        let words = query.split(separator: " ").map(String.init)
        let digits = words.filter { $0.allSatisfy(\.isNumber) }
        func score(_ m: MediaMatch) -> Int {
            var sc = 0
            let title = m.title
            for d in digits where title.range(of: "(^|\\D)\(d)(\\D|$)", options: .regularExpression) != nil { sc += 10 }
            if !digits.isEmpty && digits.allSatisfy({ d in title.contains(d) }) == false { sc -= 5 }
            for w in words where w.count > 1 && title.contains(w) { sc += 2 }
            return sc
        }
        return results.enumerated()
            .sorted { a, b in
                let sa = score(a.element), sb = score(b.element)
                return sa != sb ? sa > sb : a.offset < b.offset
            }
            .map(\.element)
    }

    private static var liveCache: [String: [MediaMatch]] = [:]

    /// Search while typing: one quick request, remembered so deleting a letter is instant.
    /// nil = the request failed or a newer one replaced it.
    static func liveSearch(_ query: String) async -> [MediaMatch]? {
        let q = normalizeSpoken(query.trimmingCharacters(in: .whitespacesAndNewlines))
        if let hit = liveCache[q] { return hit }
        guard let r = await searchTMDB(q), !Task.isCancelled else { return nil }
        let ranked = rank(r, for: q)
        if liveCache.count > 200 { liveCache.removeAll() }
        liveCache[q] = ranked
        return ranked
    }

    static func search(_ query: String) async -> [MediaMatch] {
        let raw = await searchUnranked(normalizeSpoken(query))
        return rank(raw, for: normalizeSpoken(query))
    }

    private static func searchUnranked(_ query: String) async -> [MediaMatch] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        let hebrew = q.range(of: "\\p{Hebrew}", options: .regularExpression) != nil
        if !store.tmdbKey.isEmpty {
            if let r = await searchTMDBRetrying(q), !r.isEmpty { return r }
            // Spoken/typed names are often a bit off ("הנוקמים מלחמת האזרחים" is really
            // "קפטן אמריקה: מלחמת האזרחים") – try without the first word, then without the last.
            let words = q.split(separator: " ").map(String.init)
            if words.count > 1 {
                var alts = [words.dropFirst().joined(separator: " ")]
                if let last = words.last, !last.allSatisfy(\.isNumber) {
                    alts.append(words.dropLast().joined(separator: " "))
                } else if words.count > 2 {
                    // keep the number, drop the word before it
                    alts.append((words.dropLast(2) + [words.last!]).joined(separator: " "))
                }
                for alt in alts {
                    if let r = await searchTMDBRetrying(alt), !r.isEmpty { return r }
                }
            }
        }
        // The fallback catalog only knows English names – useless for Hebrew queries.
        return hebrew ? [] : await searchCinemeta(q)
    }

    /// TMDB can answer "too many requests" for a moment – wait and try again.
    private static func searchTMDBRetrying(_ q: String) async -> [MediaMatch]? {
        for attempt in 0..<3 {
            if let r = await searchTMDB(q) { return r }
            if Task.isCancelled { return nil }
            try? await Task.sleep(nanoseconds: UInt64(700_000_000 * (attempt + 1)))
        }
        return nil
    }

    /// nil = request failed, [] = no results.
    private static func searchTMDB(_ q: String) async -> [MediaMatch]? {
        let key = store.tmdbKey.trimmingCharacters(in: .whitespaces)
        var comps = URLComponents(string: "https://api.themoviedb.org/3/search/multi")!
        var items = [URLQueryItem(name: "query", value: q), URLQueryItem(name: "language", value: "he-IL")]
        let bearer = key.count > 40
        if !bearer { items.append(URLQueryItem(name: "api_key", value: key)) }
        comps.queryItems = items
        var r = URLRequest(url: comps.url!, timeoutInterval: 10)
        if bearer { r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        guard let (data, resp) = try? await URLSession.shared.data(for: r),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = j["results"] as? [[String: Any]] else { return nil }
        return results.compactMap { o in
            let mt = o["media_type"] as? String
            guard mt == "movie" || mt == "tv", let id = o["id"] as? Int else { return nil }
            let isTV = mt == "tv"
            let date = (o[isTV ? "first_air_date" : "release_date"] as? String) ?? ""
            let poster = (o["poster_path"] as? String).flatMap { URL(string: "https://image.tmdb.org/t/p/w185\($0)") }
            return MediaMatch(title: (o[isTV ? "name" : "title"] as? String) ?? "",
                              year: date.count >= 4 ? String(date.prefix(4)) : nil,
                              type: isTV ? "series" : "movie", tmdb: id, imdb: nil, poster: poster,
                              overview: o["overview"] as? String)
        }
    }

    /// Stremio's public catalog – no key needed (English names).
    private static func searchCinemeta(_ q: String) async -> [MediaMatch] {
        let enc = q.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? q
        var out: [MediaMatch] = []
        for type in ["movie", "series"] {
            guard let url = URL(string: "https://v3-cinemeta.strem.io/catalog/\(type)/top/search=\(enc).json"),
                  let (data, _) = try? await URLSession.shared.data(from: url),
                  let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let metas = j["metas"] as? [[String: Any]] else { continue }
            out += metas.prefix(8).compactMap { m in
                guard let id = m["imdb_id"] as? String ?? m["id"] as? String, id.hasPrefix("tt") else { return nil }
                return MediaMatch(title: m["name"] as? String ?? "", year: m["releaseInfo"] as? String,
                                  type: type, tmdb: nil, imdb: id,
                                  poster: (m["poster"] as? String).flatMap(URL.init(string:)),
                                  overview: m["description"] as? String)
            }
        }
        return out
    }

    // MARK: play

    enum Outcome { case failed, opened, playing, noSource }

    /// Connects (if needed), wakes the TV, opens the title in Nuvio and presses Play.
    /// Returns when it really plays; `note` tells what is happening on the way.
    @discardableResult
    static func play(_ m: MediaMatch, episode: Episode? = nil, at: Double? = nil, note: @escaping (String) -> Void = { _ in }) async -> Outcome {
        if inPopcorn, let id = m.tmdb { return await playInPopcorn(m.type, id, episode, at) }
        if let episode { return await play(episode, of: m, note: note) }
        if m.type == "movie", store.useADB, store.siriAutoPlay, let direct = await playMovie(m, note: note) { return direct }
        return await play(link: m.nuvioLink, note: note)
    }

    static let popcorn = "com.ozan.popcorn"
    /// Popcorn on the streamer has a player of its own. It is used once the owner said so, here or by sending a title from Popcorn on the phone.
    static var inPopcorn: Bool {
        get { UserDefaults.standard.bool(forKey: "playInPopcorn") }
        set { UserDefaults.standard.set(newValue, forKey: "playInPopcorn") }
    }

    /// One link says everything: which title, which episode, from which moment. It finds the source by itself.
    private static func playInPopcorn(_ type: String, _ id: Int, _ e: Episode?, _ at: Double?) async -> Outcome {
        let remote = RemoteSession.shared
        guard await ensureConnected() else { return .failed }
        if !remote.isOn {
            remote.press(.power)
            await pause(3)
        }
        var link = "popcorn://play/\(type)/\(id)", q: [String] = []
        if let e { q += ["s=\(e.season)", "e=\(e.number)"] }
        if let at, at > 20 { q.append("at=\(Int(at))") }
        if !q.isEmpty { link += "?" + q.joined(separator: "&") }
        guard store.useADB, let host = store.defaultDevice?.host else {
            remote.launch(link)
            return .opened
        }
        // Only numbers and names of our own are in it, so the quotes hold.
        let out = await ADB.shared.shell("am start -a android.intent.action.VIEW -d '\(link)' -p \(popcorn) 2>&1", host: host, timeout: 12)
        if out?.contains("Starting") != true || out?.contains("Error") == true { remote.launch(link) }
        if type == "series", let e { Episodes.remember(show: id, season: e.season, number: e.number) }
        await pause(1.5)
        let start = Date()
        while Date().timeIntervalSince(start) < 45 {
            if let i = await ADB.shared.mediaInfo(package: popcorn, host: host), i.playing { return .playing }
            await pause(0.7)
        }
        return .opened
    }

    /// A movie, straight to its sources: no title page and no Play button to wait for.
    /// nil: it didn't work this way, so open the page and press Play like before.
    private static func playMovie(_ m: MediaMatch, note: @escaping (String) -> Void) async -> Outcome? {
        let remote = RemoteSession.shared
        async let known = Episodes.target(for: m, nil)
        guard await ensureConnected() else { return .failed }
        guard let host = store.defaultDevice?.host, let target = await known, target.content.hasPrefix("tt") else { return nil }
        if !remote.isOn {
            remote.press(.power)
            await pause(3)
        }
        if await ADB.shared.nuvioIsPlaying(host: host) {
            remote.press(.back)             // lets Nuvio save where the current one stopped
            await pause(1)
        }
        guard await ADB.shared.openStream(target, name: m.title,
                                          poster: m.poster?.absoluteString, episode: nil, host: host) else { return nil }
        await waitForNuvio(host)
        if let seen = await ADB.shared.waitForPlayback(idle: 40, max: 90, host: host) {
            guard let first = settled(seen) else { return nil }
            return await settleOnSource(first: first, host: host, link: m.nuvioLink, note: note)
        }
        let start = Date()
        while !(await ADB.shared.nuvioIsPlaying(host: host)) {
            if Date().timeIntervalSince(start) > 40 { return nil }
            await pause(0.4)
        }
        return await settleOnSource(host: host, link: m.nuvioLink, note: note)
    }

    /// One episode. Nuvio goes straight to its sources and plays, so there is no Play button to press.
    private static func play(_ e: Episode, of m: MediaMatch, note: @escaping (String) -> Void) async -> Outcome {
        let remote = RemoteSession.shared
        async let known = Episodes.target(for: m, e)
        guard await ensureConnected(), let host = store.defaultDevice?.host, let target = await known else { return .failed }
        if !remote.isOn {
            remote.press(.power)
            await pause(3)
        }
        if await ADB.shared.nuvioIsPlaying(host: host) {
            remote.press(.back)             // lets Nuvio save where the current one stopped
            await pause(1)
        }
        guard await ADB.shared.openStream(target, name: m.title,
                                           poster: m.poster?.absoluteString, episode: e, host: host) else { return .failed }
        await waitForNuvio(host)
        for source in 2...6 {
            var now = await settle(host: host)
            if now == .unknown && source == 2 { now = await settle(host: host) }       // a cold start takes longer
            switch now {
            case .playing:
                if let id = m.tmdb { Episodes.remember(show: id, season: e.season, number: e.number) }
                return .playing
            case .unknown: return .opened
            case .notice:
                guard source <= 5 else { return .noSource }
                note("המקור לא מוכן, מנסה מקור \(source)…")
                await openEpisodeSource(source)
            }
        }
        return .noSource
    }

    /// Back from the player, Nuvio stands on the episode in the series page. The menu key opens its
    /// options, and "play manually" is the last of them; then number `n` from the top of the sources.
    private static func openEpisodeSource(_ n: Int) async {
        let remote = RemoteSession.shared
        remote.press(.back)
        await pause(5)
        remote.press(.menu)
        await pause(1.2)
        for _ in 0..<10 {
            remote.press(.down)
            await pause(0.12)
        }
        remote.press(.center)
        await pause(6)                      // the sources arrive one by one
        for _ in 1..<n {
            remote.press(.down)
            await pause(0.3)
        }
        remote.press(.center)
        await pause(2)
    }

    @discardableResult
    static func play(link: String, note: @escaping (String) -> Void = { _ in }) async -> Outcome {
        #if DEBUG
        if UserDefaults.standard.string(forKey: "demo") == "launch" {
            await pause(8)
            return .playing
        }
        #endif
        let parts = link.split(separator: "/").map(String.init)         // nuvio:, tmdb, movie, 603
        if inPopcorn, parts.count == 4, parts[1] == "tmdb", let id = Int(parts[3]) { return await playInPopcorn(parts[2], id, parts[2] == "series" ? Episodes.last(show: id) : nil, nil) }
        let remote = RemoteSession.shared
        guard await ensureConnected() else { return .failed }
        if !remote.isOn {
            remote.press(.power)
            await pause(3)
        }
        guard store.useADB, let host = store.defaultDevice?.host else { return await playWithoutADB(link) }

        if await ADB.shared.nuvioIsPlaying(host: host) {
            remote.press(.back)             // lets Nuvio save where the current movie stopped
            await pause(1)
        }
        if !(await ADB.shared.openFresh(link: link, host: host)) { remote.launch(link) }
        guard store.siriAutoPlay else { return .opened }
        await waitForNuvio(host)
        guard store.playRescue else {
            await pause(store.siriDelayWarm + 2)
            remote.press(.center)
            return .opened
        }
        return await watchAndPlay(host: host, link: link, note: note)
    }

    /// Only the remote connection: step back to Nuvio's home (it ignores a new title while
    /// a title page is on top), open the title and press Play after a fixed wait.
    private static func playWithoutADB(_ link: String) async -> Outcome {
        let remote = RemoteSession.shared
        let warm = remote.currentApp?.contains("nuvio") ?? false
        if warm {
            remote.press(.up)
            await pause(0.6)
            remote.press(.back)
            await pause(1.3)
        }
        remote.launch(link)
        if store.siriAutoPlay {
            await pause(warm ? store.siriDelayWarm : store.siriDelayCold)
            remote.press(.center)
        }
        return .opened
    }

    private static func pause(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
    }

    private static func waitForNuvio(_ host: String) async {
        await pause(1)                      // the old screens are going away
        for _ in 0..<60 {
            if await ADB.shared.nuvioInForeground(host: host) { return }
            await pause(0.25)
        }
    }

    /// Starts playing and keeps the app alive in the background until done,
    /// so Siri can answer right away.
    static func playInBackground(link: String) {
        var task = UIBackgroundTaskIdentifier.invalid
        task = UIApplication.shared.beginBackgroundTask(withName: "play") {
            UIApplication.shared.endBackgroundTask(task)
        }
        Task {
            AudioKeeper.shared.hold(true)          // background time is ~30s; slow pages need more
            await play(link: link)
            AudioKeeper.shared.hold(false)
            UIApplication.shared.endBackgroundTask(task)
        }
    }

    static func play(query: String) async -> String {
        let results = await search(query)
        guard let first = results.first else { return "לא מצאתי את \"\(query)\"" }
        guard await ensureConnected() else { return "השלט לא מצליח להתחבר לטלוויזיה" }
        MovieLibrary.shared.addFavorite(first)
        playInBackground(link: first.nuvioLink)
        return "מפעיל את \(first.title) ב-Nuvio"
    }

    /// Presses Play and stays until the movie runs. A source that turns out to be only a notice
    /// ("Torrent is being downloaded…") is replaced with the next one in the list.
    private static func watchAndPlay(host: String, link: String, note: @escaping (String) -> Void) async -> Outcome {
        let first = await pressPlay(host: host, timeout: 45)
        return await settleOnSource(first: first, host: host, link: link, note: note)
    }

    private static func settleOnSource(first: Settled? = nil, host: String, link: String, note: @escaping (String) -> Void) async -> Outcome {
        var known = first
        for source in 2...6 {
            let now: Settled
            if let k = known { now = k } else { now = await settle(host: host) }
            known = nil
            switch now {
            case .playing: return .playing
            case .unknown: return .opened
            case .notice:
                guard source <= 5 else { return .noSource }
                note("המקור לא מוכן, מנסה מקור \(source)…")
                guard await openSource(source, link: link, host: host) else { return .noSource }
            }
        }
        return .noSource
    }

    private static func playButtonVisible(_ host: String) async -> Bool {
        guard let img = await ADB.shared.quickScreen(host: host) else { return false }
        return PlayButtonDetector.hasPlayButton(img)
    }

    /// Looks at the TV every second. When Nuvio's white Play button is on screen, press OK;
    /// stop once the player opened. Slow pages just mean a longer wait.
    /// Returns what came of it, when that is already known.
    private static func pressPlay(host: String, timeout: Double) async -> Settled? {
        let remote = RemoteSession.shared
        let start = Date()
        var presses = 0
        var lastPress: Date?
        while Date().timeIntervalSince(start) < timeout {
            if await ADB.shared.nuvioIsPlaying(host: host) { return nil }
            if lastPress.map({ Date().timeIntervalSince($0) > 5 }) ?? true, await playButtonVisible(host) {
                if presses >= 4 { return nil }
                remote.press(.center)
                presses += 1
                lastPress = Date()
            } else if presses == 0 {
                await pause(0.2)
                continue
            }
            // Pressed: Nuvio looks for sources now. The TV itself says when it plays.
            switch await ADB.shared.waitForPlayback(idle: 7, max: 75, host: host) {
            case nil: await pause(0.6)
            case .idle?: break              // still looking, or the press was missed: check the button again
            case let seen?: return settled(seen)
            }
        }
        if presses == 0 { remote.press(.center) }   // last resort
        return nil
    }

    private enum Settled { case playing, notice, unknown }

    /// nil: no player opened at all.
    private static func settled(_ w: ADB.Watched) -> Settled? {
        switch w {
        case .playing(let seconds): return seconds.map { $0 < 121 } ?? false ? .notice : .playing
        case .timeout: return .unknown
        case .idle: return nil
        }
    }

    /// Waits for the picture itself: loading does not count as playing.
    /// Nuvio treats anything of up to two minutes as a notice clip, and so do we.
    private static func settle(host: String) async -> Settled {
        if let seen = await ADB.shared.waitForPlayback(idle: 45, max: 75, host: host) { return settled(seen) ?? .unknown }
        // The helper didn't run on this TV: ask from here instead.
        let start = Date()
        var unread = 0
        // The length takes a second to read, so it is asked for while the picture is still loading.
        var early: Double?
        var earlyReads = 0
        var lastEarly = Date()
        while Date().timeIntervalSince(start) < 60 {
            let now = await ADB.shared.nuvioStatus(host: host)
            if now.state == .loading, early == nil, earlyReads < 5, let pkg = now.package,
               Date().timeIntervalSince(lastEarly) > 1.5 {
                early = await ADB.shared.mediaDuration(package: pkg, host: host)
                earlyReads += 1
                lastEarly = Date()
                continue
            }
            if now.state == .playing, let pkg = now.package {
                if let early, early >= 121 { return .playing }
                if let length = await ADB.shared.mediaDuration(package: pkg, host: host) {
                    return length < 121 ? .notice : .playing
                }
                unread += 1
                if unread >= 4 { return .playing }          // a stream that doesn't tell its length
                await pause(0.5)
            }
            await pause(0.3)
        }
        return .unknown
    }

    /// Opens the title again, asks Nuvio for its list of sources (the menu key on Play →
    /// "play manually") and takes number `n` from the top.
    private static func openSource(_ n: Int, link: String, host: String) async -> Bool {
        let remote = RemoteSession.shared
        remote.press(.back)
        await pause(1)
        guard await ADB.shared.openFresh(link: link, host: host) else { return false }
        await waitForNuvio(host)
        let start = Date()
        while !(await playButtonVisible(host)) {
            if Date().timeIntervalSince(start) > 30 { return false }
            await pause(0.6)
        }
        remote.press(.menu)
        await pause(1)
        remote.press(.center)
        await pause(6)                      // the sources arrive one by one
        for _ in 1..<n {
            remote.press(.down)
            await pause(0.3)
        }
        remote.press(.center)
        await pause(2)
        return true
    }

    static func ensureConnected() async -> Bool {
        let remote = RemoteSession.shared
        if remote.isConnected { return true }
        remote.connect(to: store.defaultDevice)
        remote.knock()
        for _ in 0..<48 {
            if remote.isConnected { return true }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        return remote.isConnected
    }
}

/// Finds Nuvio's big white "Play" pill on the right half of a TV screenshot.
enum PlayButtonDetector {
    static func hasPlayButton(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage else { return false }
        let w = 192, h = 108
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        // Rows 30%–75% from the top, right 55% of the screen.
        var rowsWithPill = 0
        for y in Int(Double(h) * 0.30)..<Int(Double(h) * 0.75) {
            var run = 0, best = 0
            for x in Int(Double(w) * 0.45)..<w {
                let i = (y * w + x) * 4
                let white = px[i] > 225 && px[i + 1] > 225 && px[i + 2] > 225
                run = white ? run + 1 : 0
                best = max(best, run)
            }
            if best >= 16 { rowsWithPill += 1 }
        }
        // The pill is a few rows tall; text lines are thin and broken.
        return rowsWithPill >= 3
    }
}

/// Titles you played from the search – shown as "חיפושים אחרונים" with poster and logo.
@MainActor
final class RecentTitles: ObservableObject {
    static let shared = RecentTitles()
    @Published private(set) var items: [MediaMatch] = []
    private let key = "recentTitles"

    init() {
        if let d = UserDefaults.standard.data(forKey: key),
           let list = try? JSONDecoder().decode([MediaMatch].self, from: d) {
            items = list
        }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(items) { UserDefaults.standard.set(d, forKey: key) }
    }

    func add(_ m: MediaMatch) {
        let existingLogo = items.first(where: { $0.id == m.id })?.logo
        items.removeAll { $0.id == m.id }
        var item = m
        if item.logo == nil { item.logo = existingLogo }
        items.insert(item, at: 0)
        if items.count > 20 { items = Array(items.prefix(20)) }
        save()
        if item.logo == nil {
            Task {
                guard let logo = await Self.findLogo(item),
                      let i = self.items.firstIndex(where: { $0.id == item.id }) else { return }
                self.items[i].logo = logo
                self.save()
            }
        }
    }

    /// From a backup: after what is here already.
    func bring(_ list: [MediaMatch], gone old: [String: Date]) {
        items = Array((items + list.filter { m in !items.contains { $0.id == m.id } }).prefix(20))
        gone.merge(old) { max($0, $1) }
        UserDefaults.standard.set(gone, forKey: "goneFromShelves")
        save()
    }

    func remove(at offsets: IndexSet) {
        items.remove(atOffsets: offsets)
        save()
    }

    func clear() {
        items = []
        save()
    }

    func remove(_ m: MediaMatch) {
        items.removeAll { $0.id == m.id }
        save()
    }

    // MARK: taken off a shelf

    /// "continue|movie:12" or "watched|*series", and when. What is watched after that comes back by itself; the place in the film is kept.
    private(set) var gone = UserDefaults.standard.dictionary(forKey: "goneFromShelves") as? [String: Date] ?? [:]

    func isOff(_ shelf: String, _ m: MediaMatch, since: Date) -> Bool {
        max(gone["\(shelf)|\(m.id)"] ?? .distantPast, gone["\(shelf)|*\(m.type)"] ?? .distantPast) >= since
    }
    /// One title, or the whole shelf of films or of series.
    func takeOff(_ shelf: String, _ m: MediaMatch?, kind: WatchKind) {
        Taste.shared.objectWillChange.send()
        if let m { gone["\(shelf)|\(m.id)"] = Date() } else { gone["\(shelf)|*\(kind.rawValue)"] = Date() }
        UserDefaults.standard.set(gone, forKey: "goneFromShelves")
        guard shelf == "continue" else { return }
        items.removeAll { m == nil ? $0.type == kind.rawValue : $0.id == m?.id }
        save()
    }

    /// Title logo: TMDB (Hebrew, then English), or Stremio's logo service by IMDb id.
    static func findLogo(_ m: MediaMatch) async -> URL? {
        if let id = m.tmdb {
            let kind = m.type == "series" ? "tv" : "movie"
            if let j = await TMDB.get("/\(kind)/\(id)/images?include_image_language=he,en,null"),
               let logos = j["logos"] as? [[String: Any]], !logos.isEmpty {
                func pick(_ lang: String?) -> [String: Any]? {
                    logos.first { ($0["iso_639_1"] as? String) == lang }
                }
                if let l = pick("he") ?? pick("en") ?? logos.first,
                   let path = l["file_path"] as? String {
                    return URL(string: "https://image.tmdb.org/t/p/w300\(path)")
                }
            }
        }
        if let imdb = m.imdb {
            return URL(string: "https://images.metahub.space/logo/medium/\(imdb)/img")
        }
        return nil
    }
}
