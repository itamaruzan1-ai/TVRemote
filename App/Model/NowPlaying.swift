import Foundation
import SwiftUI
import UIKit

struct NowPlayingItem: Equatable {
    var title: String
    var originalTitle: String?
    var subtitle: String?        // year, or "עונה 1 · פרק 3 – name"
    var overview: String?
    var autoTranslated = false
    var posterURL: URL?
    var backdropURL: URL?
    var rating: Double?
    var genres: [String] = []
    var runtime: Int?
    var key: String              // identity, to avoid refetching
    var tmdbID: Int?
    var isTV = false
    var season: Int?
    var episode: Int?
    var app: String?            // the app it plays in, where the app is all that is known, or for music
    var isMusic = false
    var nameless = false        // something plays, and the app doesn't say what
    var picked = false          // the owner said what it is

    /// Is there something to read? For a series only a synopsis of the episode itself counts.
    var hasInfo: Bool { overview != nil && (!isTV || episode != nil) }
}

/// Where the TV is inside the movie or episode.
struct PlaybackPosition: Equatable {
    var package: String
    var position: Double
    var duration: Double
    var playing: Bool
    var date = Date()

    var current: Double { min(duration, position + (playing ? Date().timeIntervalSince(date) : 0)) }
}

/// Figures out what is playing (Trakt "watching now", or the TV's media session via ADB)
/// and enriches it with Hebrew title, poster and synopsis from TMDB.
@MainActor
final class NowPlaying: ObservableObject {
    static let shared = NowPlaying()
    @Published private(set) var item: NowPlayingItem?
    @Published var traktStatus: String = ""

    private var timer: Timer?
    @Published private(set) var isPlaying = false {
        didSet {
            // The card in Control Center follows even while the screens of the app sleep.
            if isPlaying != oldValue { DispatchQueue.main.async { NowPlayingCenter.shared.update(self.item) } }
        }
    }
    @Published private(set) var playback: PlaybackPosition?
    private var durationKey: String?
    private var duration: Double = 0
    private var durationReads = 0
    private var lastKey: String?
    private var store: Store { Store.shared }

    func start(remote: RemoteSession) {
        stop()
        guard store.nowPlaying else { item = nil; return }
        var seconds = 0
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self, weak remote] _ in
            seconds += 1
            let n = seconds
            Task { @MainActor in
                guard let self, let remote else { return }
                if n % 15 == 0 { await self.refresh(remote: remote); return }
                // In the background too, between the full looks: someone may have paused with the TV's own remote.
                if n % 15 == 8, self.item != nil, Island.shared.wanted { await self.quickState(remote: remote); return }
                // While you look at the remote: play/pause every other second, every second after a key.
                guard self.item != nil, UIApplication.shared.applicationState == .active,
                      n % 2 == 0 || Date().timeIntervalSince(remote.lastKeyAt) < 3 else { return }
                await self.quickState(remote: remote)
            }
        }
        Task { await refresh(remote: remote) }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        // The TV went to sleep or disconnected. A short drop-out comes right back, so wait a little.
        let stopped = Date()
        stoppedAt = stopped
        Task {
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            guard stoppedAt == stopped, timer == nil else { return }
            clear()
        }
    }

    private var stoppedAt: Date?
    private var misses = 0
    private var quickMisses = 0

    private func clear() {
        guard !switching else { return }
        misses = 0
        quickMisses = 0
        lastKey = nil
        shown = nil
        item = nil
        playback = nil
        isPlaying = false
        WidgetFeed.shared.playing(nil)
    }

    private var expected: (playing: Bool, date: Date)?
    private var checking = false
    private var seekedAt: Date?

    /// The TV needs a moment to act on play/pause; until then what was pressed counts.
    private func settled(_ playing: Bool) -> Bool {
        if let e = expected {
            if e.playing != playing, Date().timeIntervalSince(e.date) < 2.5 { return e.playing }
            expected = nil
        }
        return playing
    }

    /// Only play/pause and position – one short question to the TV.
    private func quickState(remote: RemoteSession) async {
        guard store.useADB, remote.isConnected, !checking, let host = store.defaultDevice?.host else { return }
        checking = true
        defer { checking = false }
        let report = await ADB.shared.mediaReport(package: remote.currentApp, host: host)
        guard report.answered else { return }
        guard let info = report.info else {
            // Nuvio closed its player. Right after "back" that means you left; otherwise it may be
            // the moment between two episodes, so look a little longer.
            quickMisses += 1
            let left = AppLauncher.isHome(remote.currentApp) || Date().timeIntervalSince(remote.lastExitAt) < 8
            if quickMisses >= (left ? 2 : 4) { clear() }
            return
        }
        quickMisses = 0
        // The next song, or the next film: not in fifteen seconds, now.
        if let s = shown, s != info.title { await refresh(remote: remote); return }
        let playing = settled(info.playing)
        if isPlaying != playing { isPlaying = playing }
        if let at = seekedAt, Date().timeIntervalSince(at) < 2.5 { return }      // the jump is on its way
        guard var p = playback, p.package == info.package, let pos = info.position else { return }
        // Publish only real changes: a pause, or a jump.
        guard p.playing != playing || abs(p.current - pos) > 3 else { return }
        p.position = pos
        p.playing = playing
        p.date = Date()
        playback = p
    }

    /// Popcorn on this very phone already has it in the island.
    private(set) var inPopcorn = false
    private var source: String?          // the app that plays it
    private var shown: String?           // what the TV said the last time, word for word

    private func updatePlayback(_ info: MediaInfo?, host: String) async {
        guard let info, let pkg = info.package, let pos = info.position else { playback = nil; return }
        let key = "\(pkg):\(info.tmdb ?? 0):\(info.title):\(info.season ?? 0):\(info.episode ?? 0)"
        if key != durationKey {
            durationKey = key
            duration = 0
            durationReads = 0
        }
        // The length is read twice per title: right after an episode change the TV may still report the old one.
        if durationReads < 2, let d = await ADB.shared.mediaDuration(package: pkg, host: host), key == durationKey {
            duration = d
            durationReads += 1
        }
        playback = duration > 0
            ? PlaybackPosition(package: pkg, position: pos, duration: duration, playing: settled(info.playing)) : nil
    }

    /// Jump to a point in the movie (dragging the bar in Control Center).
    func seek(to seconds: Double, remote: RemoteSession) async {
        guard var p = playback, let host = store.defaultDevice?.host else { return }
        seekedAt = Date()
        p.position = min(max(0, seconds), p.duration)
        p.date = Date()
        playback = p
        _ = await ADB.shared.seek(package: p.package, to: p.position, host: host)
        await refreshSoon(remote: remote)
    }

    func refreshSoon(remote: RemoteSession) async {
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        await refresh(remote: remote)
    }

    private var wish = 0

    /// Play, or pause: exactly what the key showed. The one key that does both turned things around
    /// whenever the phone was wrong about the TV; this one can't. Then the TV is asked whether it happened.
    func setPlaying(_ on: Bool, remote: RemoteSession) {
        wish += 1
        let mine = wish
        remote.press(on ? .play : .pause)
        mark(on)
        Task {
            try? await Task.sleep(nanoseconds: 1_300_000_000)
            guard mine == wish, store.useADB, let host = store.defaultDevice?.host else { return }
            if let info = await ADB.shared.mediaInfo(package: remote.currentApp, host: host), info.playing != on, mine == wish {
                // The app on the TV didn't take the key: the same request, straight to its player.
                _ = await ADB.shared.shell("cmd media_session dispatch \(on ? "play" : "pause")", host: host, timeout: 6)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
            guard mine == wish else { return }
            expected = nil                  // from here on only what the TV says
            await refresh(remote: remote)
        }
    }

    private func mark(_ playing: Bool) {
        isPlaying = playing
        expected = (playing, Date())
        if var p = playback {
            p.position = p.current
            p.date = Date()
            p.playing = playing
            playback = p
        }
    }

    /// Flip the play/pause glyph right away, then correct it from the TV's real state.
    func playPausePressed(remote: RemoteSession, playing: Bool? = nil) {
        mark(playing ?? !isPlaying)
        Task {
            await refreshSoon(remote: remote)
            // Once more when what was pressed no longer counts, only what the TV says.
            try? await Task.sleep(nanoseconds: 1_300_000_000)
            await refresh(remote: remote)
        }
    }

    func refresh(remote: RemoteSession) async {
        guard store.nowPlaying, remote.isConnected else { return }
        defer {
            Watched.shared.tick(item, playing: isPlaying, playback: playback)
            SleepTimer.shared.follow()
            NowPlayingCenter.shared.update(item)            // also notices a pause that lasts too long
        }

        var info: MediaInfo?
        if store.useADB, let host = store.defaultDevice?.host {
            info = await ADB.shared.mediaInfo(package: remote.currentApp, host: host)
            isPlaying = settled(info?.playing ?? false)
            await updatePlayback(info, host: host)
            shown = info?.title
            source = info?.package
            inPopcorn = info?.island != nil && info?.island == HomeNumber.mine
        } else {
            inPopcorn = false
            source = nil
            playback = nil
        }

        // Music, and the apps that only say that they play.
        if let info, info.song || info.nameless {
            let key = (info.song ? "song:" : "app:\(info.package ?? ""):") + info.title
            // Browsing in Netflix looks like a pause. It counts from the moment that something really played.
            if info.nameless, !info.playing, key != lastKey { clear(); return }
            misses = 0
            guard key != lastKey else { return }
            lastKey = key
            if info.song {
                let parts = info.title.components(separatedBy: ", ")
                item = NowPlayingItem(title: parts[0], subtitle: parts.count > 1 ? parts[1] : nil, key: key, app: info.package, isMusic: true)
                Task {
                    guard let s = await Songs.find(info.title), lastKey == key else { return }
                    item?.title = s.title
                    item?.subtitle = s.artist
                    item?.posterURL = s.cover
                }
            } else {
                item = NowPlayingItem(title: info.title, subtitle: "לחיצה לבחירת הסרט או הסדרה", key: key, app: info.package, nameless: true)
            }
            return
        }

        // 1) Trakt – Nuvio scrobbles there.
        if !store.traktAccess.isEmpty, let w = await traktWatching() {
            if w.key != lastKey {
                lastKey = w.key
                item = await enrich(w)
                rememberEpisode()
                translateOverview()
            }
            return
        }

        // 2) ADB – the media session of the app that is open.
        if let info {
            misses = 0
            let key = "adb:\(info.tmdb ?? 0):\(info.title):\(info.season ?? 0):\(info.episode ?? 0)"
            if key != lastKey {
                lastKey = key
                let base = Watching(kind: info.season != nil ? "episode" : "movie", title: Self.clean(info.title),
                                    year: info.year, tmdb: info.tmdb ?? launchedID(series: info.season != nil), traktID: nil,
                                    season: info.season, episode: info.episode, episodeTitle: nil,
                                    poster: nil, key: key)
                item = await enrich(base)
                rememberEpisode()
                translateOverview()
            }
            return
        }

        // Nothing is playing. Once may be the gap between episodes; leaving the app is final.
        misses += 1
        if misses >= 2 || AppLauncher.isHome(remote.currentApp) { clear() }
    }

    /// The owner says what plays in an app that keeps it to itself.
    func name(_ m: MediaMatch) async {
        guard let now = item, now.nameless || now.picked else { return }
        let series = m.type == "series"
        var new = await enrich(Watching(kind: series ? "episode" : "movie", title: m.title, year: m.year.flatMap { Int($0.prefix(4)) }, tmdb: m.tmdb, key: now.key))
        guard item?.key == now.key else { return }
        new.app = now.app
        new.picked = true
        item = new
        translateOverview()
        NowPlayingCenter.shared.update(new)
    }

    private var launched: (match: MediaMatch, date: Date)?

    /// The remote itself just started this title, so what plays is known at once; the details follow.
    func adopt(_ m: MediaMatch, episode: Episode?) {
        launched = (m, Date())
        misses = 0
        quickMisses = 0
        isPlaying = true
        if let id = item?.tmdbID, id == m.tmdb { return }
        let poster = m.poster?.absoluteString.replacingOccurrences(of: "/w\\d+/", with: "/w500/", options: .regularExpression)
        item = NowPlayingItem(title: m.title, subtitle: episode?.label ?? m.year, posterURL: poster.flatMap { URL(string: $0) },
                              key: "launched:\(m.id)", tmdbID: m.tmdb, isTV: m.type == "series",
                              season: episode?.season, episode: episode?.number)
        lastKey = nil
    }

    /// The exact title behind what the TV reports, when it was started from here a moment ago.
    private func launchedID(series: Bool) -> Int? {
        guard let l = launched, Date().timeIntervalSince(l.date) < 45, (l.match.type == "series") == series else { return nil }
        return l.match.tmdb
    }

    /// So the page of the series knows where you are.
    private func rememberEpisode() {
        guard let now = item, now.isTV, let id = now.tmdbID, let s = now.season, s > 0, let e = now.episode else { return }
        Episodes.remember(show: id, season: s, number: e)
    }

    /// No one wrote this synopsis in Hebrew: show the English one, then swap in a translation.
    private func translateOverview() {
        guard let now = item, let text = now.overview, !HebrewText.isHebrew(text) else { return }
        Task {
            guard let he = await HebrewText.translate(text), item?.key == now.key else { return }
            item?.overview = he
            item?.autoTranslated = true
        }
    }

    // MARK: next episode

    struct EpisodeBanner: Equatable { var text: String; var back: Bool }
    /// "Next/previous episode" banner while it is on screen.
    @Published private(set) var nextBanner: EpisodeBanner?

    /// The episode on screen in Nuvio, or a banner that says why there is none.
    private func currentEpisode(_ remote: RemoteSession, back: Bool) async -> (Int, Int)? {
        guard nextBanner == nil else { return nil }
        if let now = item, now.isTV, let s = now.season, let e = now.episode,
           remote.currentApp?.contains("nuvio") == true || playsInPopcorn(remote) { return (s, e) }
        await flashBanner("זמין כשמתנגן פרק בפופקורן או ב-Nuvio", back: back)
        return nil
    }

    /// Opens Nuvio's player controls; the focus lands on play/pause.
    private func openControls(_ remote: RemoteSession) async {
        if playback?.playing == false {
            remote.press(.play)
            isPlaying = true
        }
        // Start from a clean screen: Nuvio hides its controls 3 seconds after the last key.
        await pause(3.8 - Date().timeIntervalSince(remote.lastKeyAt))
        remote.press(.down)
        await pause(0.9)
    }

    private func pause(_ seconds: Double) async {
        if seconds > 0 { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
    }

    /// Waits until the TV reports another episode.
    private func waitForChange(_ remote: RemoteSession, from before: String?, tries: Int) async -> Bool {
        for _ in 0..<tries {
            await pause(1.5)
            await refresh(remote: remote)
            if lastKey != nil && lastKey != before { return true }
        }
        return false
    }

    /// By what really plays: which app is open the TV tells only now and then.
    private func playsInPopcorn(_ remote: RemoteSession) -> Bool { source == MediaLauncher.popcorn || remote.currentApp == MediaLauncher.popcorn }

    /// Nuvio has no key for it, so press its own button – always the one right of play/pause.
    func nextEpisode(remote: RemoteSession) async {
        if item?.isMusic == true { remote.press(.next); await flashBanner("השיר הבא", back: false); return }
        guard let (s, e) = await currentEpisode(remote, back: false) else { return }
        nextBanner = .init(text: "עובר לפרק הבא…", back: false)
        var following: Episode?
        if let id = item?.tmdbID, await aired(id, s, e) != nil {      // TMDB knows this series
            if await aired(id, s, e + 1) == true {
                nextBanner = .init(text: "עונה \(s) · פרק \(e + 1)", back: false)
                following = Episode(season: s, number: e + 1)
            } else if await aired(id, s + 1, 1) == true {
                nextBanner = .init(text: "עונה \(s + 1) · פרק 1", back: false)
                following = Episode(season: s + 1, number: 1)
            } else {
                await flashBanner("אין עדיין פרק הבא", back: false)
                return
            }
        }
        if playsInPopcorn(remote) {
            // It has a key for it, and knows its next one. Only if nothing comes of it the episode is sent there.
            let before = lastKey
            remote.press(.next)
            if !(await waitForChange(remote, from: before, tries: 5)), lastKey == before, let following { _ = await start(following, remote) }
            nextBanner = nil
            return
        }
        let before = lastKey
        await openControls(remote)
        remote.press(.right)
        await pause(0.35)
        remote.press(.center)
        if !(await waitForChange(remote, from: before, tries: 8)), let to = following, store.useADB,
           let host = store.defaultDevice?.host, lastKey == before, await ADB.shared.nuvioIsPlaying(host: host) {
            _ = await start(to, remote)             // the button was missed and the old episode still runs
        }
        nextBanner = nil
    }

    /// Nuvio has no such button, so the episode is started by itself, as from the list of episodes.
    func previousEpisode(remote: RemoteSession) async {
        if item?.isMusic == true { remote.press(.previous); await flashBanner("השיר הקודם", back: true); return }
        guard let (s, e) = await currentEpisode(remote, back: true) else { return }
        guard store.useADB, let id = item?.tmdbID else {
            await flashBanner("לא הצלחתי לזהות את הסדרה", back: true)
            return
        }
        nextBanner = .init(text: e > 1 ? "עונה \(s) · פרק \(e - 1)" : "עובר לפרק הקודם…", back: true)
        var target = Episode(season: s, number: e - 1)
        if e > 1 {
            if let known = await Episodes.load(show: id, season: s)?.first(where: { $0.number == e - 1 }) { target = known }
        } else {
            // The first of a season: back to the last of the one before.
            guard s > 1, let last = await Episodes.load(show: id, season: s - 1)?.last(where: \.aired) else {
                await flashBanner("זה הפרק הראשון", back: true)
                return
            }
            target = last
            nextBanner = .init(text: last.label, back: true)
        }
        if await start(target, remote) {
            nextBanner = nil
        } else {
            await flashBanner("לא הצלחתי לעבור לפרק הקודם", back: true)
        }
    }

    /// While one episode is replaced by another nothing plays for some seconds; that is not the end.
    private var switching = false

    private func start(_ e: Episode, _ remote: RemoteSession) async -> Bool {
        guard let now = item, let id = now.tmdbID else { return false }
        let m = MediaMatch(title: now.title, year: nil, type: "series", tmdb: id, imdb: nil, poster: now.posterURL, overview: nil)
        switching = true
        defer { switching = false }
        let outcome = await MediaLauncher.play(m, episode: e)
        guard outcome == .playing || outcome == .opened else { return false }
        adopt(m, episode: e)
        await refresh(remote: remote)
        return true
    }

    /// "פרק 2 - למבורגיני" → "למבורגיני": the number is written anyway.
    nonisolated private static func episodeName(_ name: String?, _ number: Int) -> String? {
        guard let name else { return nil }
        let bare = name.replacingOccurrences(of: "^(פרק|Episode)\\s*\(number)(?!\\d)\\s*[-–:.|]*\\s*", with: "", options: .regularExpression)
        return bare.isEmpty ? nil : bare
    }

    private func flashBanner(_ text: String, back: Bool) async {
        nextBanner = .init(text: text, back: back)
        await pause(1.8)
        nextBanner = nil
    }

    /// true: aired, false: known but not aired yet, nil: TMDB has no such episode.
    private func aired(_ id: Int, _ season: Int, _ episode: Int) async -> Bool? {
        guard let ep = await tmdb("/tv/\(id)/season/\(season)/episode/\(episode)") else { return nil }
        guard let date = ep["air_date"] as? String, !date.isEmpty else { return false }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return date <= f.string(from: Date())
    }

    // MARK: Trakt

    struct Watching {
        var kind: String              // movie / episode
        var title: String
        var year: Int?
        var tmdb: Int?
        var traktID: Int?
        var season: Int?
        var episode: Int?
        var episodeTitle: String?
        var poster: URL?
        var key: String
    }

    private func traktWatching() async -> Watching? {
        guard let (data, code) = await Trakt.get("/users/me/watching?extended=images") else { return nil }
        guard code == 200,
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = j["type"] as? String else { return nil }

        func poster(_ o: [String: Any]?) -> URL? {
            guard let imgs = o?["images"] as? [String: Any],
                  let p = (imgs["poster"] as? [String])?.first else { return nil }
            return URL(string: p.hasPrefix("http") ? p : "https://" + p)
        }

        if type == "episode", let show = j["show"] as? [String: Any], let ep = j["episode"] as? [String: Any] {
            let ids = show["ids"] as? [String: Any]
            let s = ep["season"] as? Int, e = ep["number"] as? Int
            return Watching(kind: "episode", title: show["title"] as? String ?? "",
                            year: show["year"] as? Int, tmdb: ids?["tmdb"] as? Int, traktID: ids?["trakt"] as? Int,
                            season: s, episode: e, episodeTitle: ep["title"] as? String,
                            poster: poster(show), key: "ep:\(ids?["trakt"] ?? 0):\(s ?? 0):\(e ?? 0)")
        }
        if let movie = j["movie"] as? [String: Any] {
            let ids = movie["ids"] as? [String: Any]
            return Watching(kind: "movie", title: movie["title"] as? String ?? "",
                            year: movie["year"] as? Int, tmdb: ids?["tmdb"] as? Int, traktID: ids?["trakt"] as? Int,
                            season: nil, episode: nil, episodeTitle: nil,
                            poster: poster(movie), key: "mv:\(ids?["trakt"] ?? 0)")
        }
        return nil
    }

    func traktLogout() {
        store.traktAccess = ""
        store.traktRefresh = ""
        traktStatus = ""
        item = nil
        lastKey = nil
    }

    // MARK: TMDB

    private func tmdb(_ path: String, _ query: [String: String] = [:]) async -> [String: Any]? {
        let key = store.tmdbKey.trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { return nil }
        var comps = URLComponents(string: "https://api.themoviedb.org/3" + path)!
        var items = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        let bearer = key.count > 40
        if !bearer { items.append(URLQueryItem(name: "api_key", value: key)) }
        comps.queryItems = items
        var r = URLRequest(url: comps.url!, timeoutInterval: 12)
        if bearer { r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        guard let (data, resp) = try? await URLSession.shared.data(for: r),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private func img(_ path: Any?, _ size: String) -> URL? {
        guard let p = path as? String, !p.isEmpty else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/\(size)\(p)")
    }

    private func enrich(_ w: Watching) async -> NowPlayingItem {
        var item = NowPlayingItem(title: w.title, subtitle: w.year.map(String.init), posterURL: w.poster, key: w.key)
        if w.kind == "episode", let s = w.season, let e = w.episode {
            item.subtitle = "עונה \(s) · פרק \(e)" + (Self.episodeName(w.episodeTitle, e).map { " – \($0)" } ?? "")
            item.season = s
            item.episode = e
        }

        var tmdbID = w.tmdb
        var isTV = w.kind == "episode"
        if tmdbID == nil, let found = await tmdb("/search/multi", ["query": w.title, "language": "he-IL"]),
           let results = found["results"] as? [[String: Any]],
           let fitting = Optional(results.filter {
               let type = $0["media_type"] as? String
               return type == "tv" || (type == "movie" && w.kind != "episode")
           }),
           // Films of one series share a name; the year tells them apart.
           let first = fitting.first(where: { r in w.year.map { ((r["release_date"] ?? r["first_air_date"]) as? String)?.hasPrefix(String($0)) == true } ?? false }) ?? fitting.first {
            tmdbID = first["id"] as? Int
            isTV = (first["media_type"] as? String) == "tv"
        }

        item.tmdbID = tmdbID
        item.isTV = isTV
        if let id = tmdbID, let d = await tmdb(isTV ? "/tv/\(id)" : "/movie/\(id)", ["language": "he-IL"]) {
            let heTitle = (d[isTV ? "name" : "title"] as? String) ?? w.title
            item.title = heTitle
            let orig = d[isTV ? "original_name" : "original_title"] as? String
            item.originalTitle = (orig != heTitle) ? orig : nil
            item.overview = (d["overview"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            item.posterURL = img(d["poster_path"], "w500") ?? item.posterURL
            item.backdropURL = img(d["backdrop_path"], "w780")
            item.rating = d["vote_average"] as? Double
            item.genres = (d["genres"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
            item.runtime = d["runtime"] as? Int
            if !isTV, let date = d["release_date"] as? String, date.count >= 4 { item.subtitle = String(date.prefix(4)) }

            if isTV, let s = w.season, let e = w.episode {
                // The synopsis must be about this episode, never about the whole series.
                let path = "/tv/\(id)/season/\(s)/episode/\(e)"
                func text(_ v: Any?) -> String? { (v as? String).flatMap { $0.isEmpty ? nil : $0 } }
                item.overview = nil
                if let ep = await tmdb(path, ["language": "he-IL"]) {
                    let name = text(ep["name"]) ?? w.episodeTitle
                    item.subtitle = "עונה \(s) · פרק \(e)" + (Self.episodeName(name, e).map { " – \($0)" } ?? "")
                    item.overview = text(ep["overview"])
                    item.backdropURL = img(ep["still_path"], "w780") ?? item.backdropURL
                    item.runtime = ep["runtime"] as? Int ?? item.runtime
                }
                if item.overview == nil, let tid = w.traktID, !store.traktClientID.isEmpty,
                   let (data, code) = await Trakt.get("/shows/\(tid)/seasons/\(s)/episodes/\(e)/translations/he", auth: false), code == 200,
                   let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                    item.overview = list.lazy.compactMap { text($0["overview"]) }.first
                }
                if item.overview == nil, let en = await tmdb(path, ["language": "en-US"]) {
                    item.overview = text(en["overview"])
                }
            } else if item.overview == nil,
                      let en = await tmdb(isTV ? "/tv/\(id)" : "/movie/\(id)", ["language": "en-US"]),
                      let o = en["overview"] as? String, !o.isEmpty {
                item.overview = o
            }
        } else if let tid = w.traktID, !store.traktClientID.isEmpty {
            // No TMDB key: Hebrew translation from Trakt itself.
            let path = w.kind == "episode" ? "/shows/\(tid)/translations/he" : "/movies/\(tid)/translations/he"
            if let (data, code) = await Trakt.get(path, auth: false), code == 200,
               let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
               let t = arr.first {
                if let ht = t["title"] as? String, !ht.isEmpty { item.originalTitle = w.title; item.title = ht }
                if w.kind != "episode", let o = t["overview"] as? String, !o.isEmpty { item.overview = o }
            }
        }
        return item
    }

    /// "X-Men.Apocalypse.2016.1080p.BluRay" → "X-Men Apocalypse"
    static func clean(_ s: String) -> String {
        var t = s
        if let r = t.range(of: #"\s*S\d{1,2}\s*E\d{1,3}.*$"#, options: [.regularExpression, .caseInsensitive]) {
            t.removeSubrange(r)
        }
        if !t.contains(" ") { t = t.replacingOccurrences(of: ".", with: " ").replacingOccurrences(of: "_", with: " ") }
        if let re = try? NSRegularExpression(pattern: "\\s[\\(\\[]?(19|20)\\d{2}[\\)\\]]?(\\s.*)?$"),
           let m = re.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)),
           let r = Range(m.range, in: t) {
            t = String(t[..<r.lowerBound])
        }
        return t.trimmingCharacters(in: .whitespaces)
    }
}

/// The cover of a song, and where its name ends: the TV writes song, artist and album in one line.
enum Songs {
    struct Song { var title: String; var artist: String; var cover: URL? }

    static func find(_ line: String) async -> Song? {
        func plain(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
        let whole = plain(line)
        for country in ["IL", "US"] {
            var c = URLComponents(string: "https://itunes.apple.com/search")!
            c.queryItems = [.init(name: "term", value: line.replacingOccurrences(of: ",", with: " ")), .init(name: "entity", value: "song"),
                            .init(name: "limit", value: "15"), .init(name: "country", value: country)]
            guard let u = c.url, let (d, _) = try? await URLSession.shared.data(for: URLRequest(url: u, timeoutInterval: 10)),
                  let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let list = j["results"] as? [[String: Any]] else { continue }
            let songs = list.compactMap { s -> Song? in
                guard let t = s["trackName"] as? String, let a = s["artistName"] as? String else { return nil }
                let art = (s["artworkUrl100"] as? String)?.replacingOccurrences(of: "100x100", with: "600x600")
                return Song(title: t, artist: a, cover: art.flatMap { URL(string: $0) })
            }
            // It has to be this very song, by this very artist.
            if let s = songs.first(where: { whole.hasPrefix(plain($0.title) + plain($0.artist)) }) { return s }
        }
        return nil
    }
}

#if DEBUG
extension NowPlaying {
    func demo() {
        item = NowPlayingItem(title: "גולסטאר", subtitle: "עונה 13 · פרק 15", posterURL: nil, key: "demo",
                              tmdbID: 64064, isTV: true, season: 13, episode: 15)
        isPlaying = true
    }
    func demoBanner() { nextBanner = .init(text: "עונה 13 · פרק 16", back: false) }
}
#endif
