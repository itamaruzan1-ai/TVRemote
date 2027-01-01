import UIKit
import WidgetKit

/// Keeps the home screen widgets up to date. It writes only when something really changed.
@MainActor
final class WidgetFeed {
    static let shared = WidgetFeed()
    private var board = WidgetBoard.load()
    private let born = Date()
    private var seen = false                                        // something played since the app opened
    private var last: (item: NowPlayingItem, progress: Double)?
    private var picking = false

    // MARK: playing now, and where to go on

    /// Called often, with whatever is known.
    func playing(_ item: NowPlayingItem?) {
        guard let item, !item.isMusic else {            // the widget is for films
            // Just opened: the TV wasn't asked yet, so what the widget says may still be right.
            guard seen || Date().timeIntervalSince(born) > 40 else { return }
            if let l = last { last = nil; Task { await leftOff(l.item, l.progress) } }
            if board.now != nil { board.now = nil; write() }
            return
        }
        guard let p = NowPlaying.shared.playback, p.duration > 0 else { return }
        seen = true
        let playing = NowPlaying.shared.isPlaying
        let progress = p.current / p.duration, end = Date().addingTimeInterval(p.duration - p.current)
        if let l = last, l.item.key != item.key { Task { await leftOff(l.item, l.progress) } }
        let first = last?.item.key != item.key
        last = (item, progress)
        var now = WidgetBoard.Now(title: item.title, subtitle: item.subtitle, playing: playing, start: end.addingTimeInterval(-p.duration), end: end,
                                  progress: progress, left: Int(p.duration - p.current), series: item.isTV && item.episode != nil, file: board.now?.file,
                                  logo: board.now?.logo)
        if first || board.now?.title != item.title { now.file = nil; now.logo = nil }
        if let old = board.now, old.title == now.title, old.subtitle == now.subtitle, old.playing == playing, old.series == now.series,
           playing ? abs(old.end.timeIntervalSince(end)) < 45 : abs(old.left - now.left) < 45 { return }
        board.now = now
        board.starting = nil
        write()
        if now.logo == nil, let id = item.tmdbID {
            let t = WidgetBoard.Title(title: item.title, type: item.isTV ? "series" : "movie", tmdb: id)
            Task {
                guard await storeLogo(t), board.now?.title == item.title else { return }
                board.now?.logo = t.logo
                write()
            }
        }
        guard now.file == nil, let url = item.posterURL else { return }
        let name = "w-now-\(item.tmdbID ?? 0).jpg"
        Task {
            guard await store(url, name), board.now?.title == item.title else { return }
            board.now?.file = name
            write()
        }
    }

    /// It stopped. Watched to the end: on to the next episode. In the middle: go on from there.
    private func leftOff(_ item: NowPlayingItem, _ progress: Double) async {
        guard let id = item.tmdbID, progress > 0.02 else { return }
        let t = WidgetBoard.Title(title: item.title, type: item.isTV ? "series" : "movie", tmdb: id, year: nil, poster: item.posterURL)
        let done = progress > 0.9
        if !item.isTV {
            board.movie = done ? nil : .init(title: t, progress: progress)
        } else if let s = item.season, let e = item.episode {
            if !done {
                board.series = .init(title: t, season: s, episode: e, progress: progress)
            } else if let next = await following(id, s, e) {
                board.series = .init(title: t, season: next.season, episode: next.number, progress: 0)
            } else if board.series?.title.tmdb == id {
                board.series = nil                                  // caught up
            }
        } else {
            return
        }
        if let u = item.posterURL { _ = await store(u, t.file) }
        _ = await storeLogo(t)
        write()
    }

    private func following(_ show: Int, _ s: Int, _ e: Int) async -> Episode? {
        if let n = await Episodes.load(show: show, season: s)?.first(where: { $0.number == e + 1 }) { return n.aired ? n : nil }
        return await Episodes.load(show: show, season: s + 1)?.first(where: { $0.number == 1 && $0.aired })
    }

    /// The Play button of the widget.
    func playNext() async {
        guard let next = board.next else { return }
        let m = match(next.title)
        let episode = next.season.flatMap { s in next.episode.map { Episode(season: s, number: $0) } }
        board.starting = Date()
        write()
        AudioKeeper.shared.hold(true)                               // it can take longer than iOS gives by itself
        let connected = await MediaLauncher.ensureConnected()
        Task {
            var ok = false
            if connected {
                let o = await MediaLauncher.play(m, episode: episode)
                ok = o == .playing
                if ok {
                    NowPlaying.shared.adopt(m, episode: episode)
                    NowPlaying.shared.start(remote: RemoteSession.shared)
                }
            }
            if !ok { board.starting = nil; write() }
            if ok { try? await Task.sleep(nanoseconds: 8_000_000_000) }     // until what plays holds the app awake
            AudioKeeper.shared.hold(false)
        }
    }

    private func match(_ t: WidgetBoard.Title) -> MediaMatch {
        MediaMatch(title: t.title, year: t.year, type: t.type, tmdb: t.tmdb, imdb: nil, poster: t.poster, overview: nil)
    }

    /// gabrielshalat://title/movie/123 → the title behind it.
    func title(from url: URL) -> MediaMatch? {
        guard url.host() == "title" else { return nil }
        let p = url.pathComponents.filter { $0 != "/" }
        guard p.count == 2, let id = Int(p[1]) else { return nil }
        let all = board.picks + [board.series?.title, board.movie?.title].compactMap { $0 }
        return all.first { $0.type == p[0] && $0.tmdb == id }.map(match)
    }

    /// (Apple's own TV remote took "tvremote", so a name of our own.) gabrielshalat://play/series/123?t=שם&y=2012&p=/poster.jpg&s=2&e=5&at=930, from Popcorn on this phone: what to start, which episode, and from which second.
    static func ordered(from url: URL) -> (match: MediaMatch, episode: Episode?, at: Double?)? {
        guard ["gabrielshalat", "tvremote"].contains(url.scheme ?? ""), url.host() == "play" else { return nil }
        let p = url.pathComponents.filter { $0 != "/" }
        guard p.count == 2, ["movie", "series"].contains(p[0]), let id = Int(p[1]), id > 0 else { return nil }
        let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        // Popcorn on the phone knows that the one on the TV plays by itself.
        if q.contains(where: { $0.name == "app" && $0.value == "popcorn" }) { UserDefaults.standard.set(true, forKey: "playInPopcorn") }
        func value(_ n: String) -> String? { q.first { $0.name == n }?.value.flatMap { $0.isEmpty ? nil : $0 } }
        let poster = value("p").flatMap { $0.range(of: #"^/[A-Za-z0-9]+\.jpg$"#, options: .regularExpression) == nil ? nil : URL(string: "https://image.tmdb.org/t/p/w342\($0)") }
        let m = MediaMatch(title: String((value("t") ?? "").prefix(120)), year: value("y"), type: p[0], tmdb: id, imdb: nil, poster: poster, overview: nil)
        let e = value("s").flatMap(Int.init).flatMap { s in value("e").flatMap(Int.init).map { Episode(season: s, number: $0) } }
        return (m, p[0] == "series" ? e : nil, value("at").flatMap(Double.init).flatMap { $0 > 0 && $0 < 40_000 ? $0 : nil })
    }

    // MARK: tonight

    /// The places were changed in the settings. Returns the first three as they will stand on the widget.
    func placesChanged() async -> [WidgetBoard.Title] {
        while picking { try? await Task.sleep(nanoseconds: 300_000_000) }
        // On its own, so that another change meanwhile doesn't cut the requests off.
        await Task { await refreshPicks() }.value
        return Array(board.picks.prefix(3))
    }

    /// Twelve of today's leaders, a few times a day at most, and only for someone who has the widget.
    func refreshPicks() async {
        let places = UserDefaults.standard.string(forKey: TonightSource.key) ?? TonightSource.usual
        let stale = board.picksFrom != places || board.picks.count < 3
        guard !picking, stale || Date().timeIntervalSince(board.picksDate ?? .distantPast) > 6 * 3600 else { return }
        picking = true
        defer { picking = false }
        let used = await withCheckedContinuation { c in
            WidgetCenter.shared.getCurrentConfigurations { r in c.resume(returning: (try? r.get())?.contains { $0.kind == WidgetBoard.tonight } ?? false) }
        }
        // The first time they are made anyway, so that a new widget isn't empty.
        guard used || stale else { return }
        var picks: [WidgetBoard.Title] = []
        let sources = TonightSource.places(places)
        var lists: [TonightSource: [MediaMatch]] = [:]
        for s in Set(sources).union([.movie, .series]) { lists[s] = await Taste.shared.tonight(s) }
        // Four rounds of three, each place from its own list. One that ran out borrows from the leaders.
        rounds: for _ in 0..<4 {
            for place in sources {
                var added = false
                for s in [place, .movie, .series] {
                    while !added, let m = lists[s]?.first {
                        lists[s]?.removeFirst()
                        guard let id = m.tmdb, let u = m.poster, !picks.contains(where: { $0.type == m.type && $0.tmdb == id }) else { continue }
                        let t = WidgetBoard.Title(title: m.title, type: m.type, tmdb: id, year: m.year, poster: u)
                        if await store(u, t.file) { picks.append(t); added = true }
                    }
                    if added { break }
                }
                if !added { break rounds }
            }
        }
        guard picks.count >= 3 else { return }
        board.picks = picks
        board.picksDate = Date()
        board.picksFrom = places
        WidgetBoard.page = 0
        write()
        clean()
    }

    // MARK: files

    private func write() {
        board.save()
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetBoard.playing)
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetBoard.tonight)
    }

    private func store(_ url: URL, _ name: String) async -> Bool {
        guard let file = PlayingAttributes.file(name), let i = await Pictures.shared.load(url) else { return false }
        return await Task.detached {
            let size = CGSize(width: 300, height: 450)
            let f = UIGraphicsImageRendererFormat()
            f.scale = 1
            f.opaque = true
            let small = UIGraphicsImageRenderer(size: size, format: f).image { _ in i.draw(in: CGRect(origin: .zero, size: size)) }
            return (try? small.jpegData(compressionQuality: 0.82)?.write(to: file, options: .atomic)) != nil
        }.value
    }

    /// Only Hebrew logos; without one the widget writes the name.
    private func storeLogo(_ t: WidgetBoard.Title) async -> Bool {
        guard let file = PlayingAttributes.file(t.logo), let i = await TitleLogo.image(for: match(t)), i.size.width > 0, i.size.height > 0 else { return false }
        let k = min(190 / i.size.width, 42 / i.size.height)
        let size = CGSize(width: (i.size.width * k).rounded(.up), height: (i.size.height * k).rounded(.up))
        let f = UIGraphicsImageRendererFormat()
        f.scale = 3
        f.opaque = false
        let png = UIGraphicsImageRenderer(size: size, format: f).pngData { _ in i.draw(in: CGRect(origin: .zero, size: size)) }
        return (try? png.write(to: file, options: .atomic)) != nil
    }

    private func clean() {
        guard let dir = PlayingAttributes.file("x")?.deletingLastPathComponent() else { return }
        let keep = Set(board.picks.map(\.file) + [board.now?.file, board.now?.logo, board.series?.title.file, board.series?.title.logo,
                                                  board.movie?.title.file, board.movie?.title.logo].compactMap { $0 })
        for n in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] where n.hasPrefix("w-") && !keep.contains(n) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(n))
        }
    }
}
