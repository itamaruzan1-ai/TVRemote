import ActivityKit
import Darwin
import ImageIO
import UIKit

/// The end time in the Dynamic Island. It takes the place of Apple's player card, because the island
/// has room for a wide display only while there is just one.
@MainActor
final class Island {
    static let shared = Island()
    private typealias State = PlayingAttributes.ContentState

    private var activity: Activity<PlayingAttributes>?
    private var last: State?
    private var refusals = 0            // the phone refused: the card for a while, and after three times until the next start
    private var refusedAt = Date.distantPast
    private var broken: Bool { refusals >= 3 || Date().timeIntervalSince(refusedAt) < 60 }
    /// Why there is no island, for the settings.
    private(set) var trouble: String?
    private var posterKey: String?
    private var poster: Data?
    private var posterFile: String?
    private var logoKey: String?
    private var logoFile: String?
    private var nudged: String?         // the episode whose end was already announced

    /// Should the island be used instead of the player card?
    var wanted: Bool { Store.shared.islandEndTime && !broken && ActivityAuthorizationInfo().areActivitiesEnabled }

    func show(_ item: NowPlayingItem, _ playback: PlaybackPosition?, playing: Bool) {
        // Swiped away, or ended by iOS: what is sent there is seen by nobody.
        if let a = activity, a.activityState == .dismissed || a.activityState == .ended { activity = nil; last = nil }
        if activity == nil { activity = Activity<PlayingAttributes>.activities.first { $0.activityState == .active } }
        loadPoster(item)
        loadLogo(item)
        guard let playback, playback.duration > 0 else { return }       // the length comes a moment later
        let left = max(0, playback.duration - playback.current)
        let end = Date().addingTimeInterval(left)
        var s = State(title: String(item.title.prefix(80)), subtitle: item.subtitle.map { String($0.prefix(80)) }, playing: playing,
                      start: end.addingTimeInterval(-playback.duration), end: end, left: Int(left),
                      progress: playback.current / playback.duration, poster: poster, posterFile: posterFile, logoFile: logoFile,
                      series: item.isTV && item.episode != nil, showLeft: Store.shared.islandShowsLeft)
        // Two minutes before an episode ends the island opens by itself, once, with "next episode" at hand.
        let nudge = Store.shared.islandNudge && activity != nil && playing && s.series && nudged != item.key && left > 20 && left <= 125
        if let l = last, activity != nil, l.title == s.title, l.subtitle == s.subtitle, l.playing == s.playing,
           l.poster == s.poster, l.posterFile == s.posterFile, l.logoFile == s.logoFile, l.series == s.series, l.showLeft == s.showLeft, !nudge {
            // The island runs on its own. Only a jump, or a drift that can be noticed, is worth an update.
            let same = playing ? abs(l.end.timeIntervalSince(s.end)) < 12 : abs(l.left - s.left) < 12
            if same { return }
        }
        if let old = last, playing, old.playing, abs(old.end.timeIntervalSince(s.end)) < 12 { s.end = old.end; s.start = old.start }
        // Long after the end nothing here is true any more (say, the app was closed by hand).
        let content = ActivityContent(state: s, staleDate: end.addingTimeInterval(playing ? 300 : 3 * 3600))
        if let activity {
            last = s
            if nudge {
                nudged = item.key
                let alert = AlertConfiguration(title: "הפרק נגמר עוד רגע", body: "אפשר לעבור לפרק הבא", sound: .named("quiet.wav"))
                send { await activity.update(content, alertConfiguration: alert) }
            } else {
                send { await activity.update(content) }
            }
            return
        }
        // iOS lets it start only while the app is on the screen; otherwise it starts when you come back.
        guard UIApplication.shared.applicationState == .active else { return }
        do {
            do { activity = try Activity.request(attributes: PlayingAttributes(), content: content) } catch {
                // Too much for one message? Then first without the picture.
                s.poster = nil
                activity = try Activity.request(attributes: PlayingAttributes(), content: ActivityContent(state: s, staleDate: content.staleDate))
            }
            last = s
            refusals = 0
            trouble = nil
        } catch {
            refusals += 1
            refusedAt = Date()
            trouble = "\(error)"
            DispatchQueue.main.async { NowPlayingCenter.shared.update(item) }
        }
    }

    /// One after the other: an older picture must never arrive last and stay.
    private var line: Task<Void, Never>?
    private func send(_ work: @escaping @Sendable () async -> Void) {
        let before = line
        line = Task {
            await before?.value
            await work()
        }
    }

    func end() {
        activity = nil
        last = nil
        for a in Activity<PlayingAttributes>.activities {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
    }

    /// The network may be away for a moment, mostly while the app is behind. Once more, and again, as long as it is the same title.
    private static func patiently(_ key: String?, _ now: () -> String?, _ load: () async -> UIImage?) async -> UIImage? {
        for wait in [0, 4, 15, 45] as [UInt64] {
            if wait > 0 { try? await Task.sleep(nanoseconds: wait * 1_000_000_000) }
            guard key == now() else { return nil }
            if let i = await load() { return key == now() ? i : nil }
        }
        return nil
    }

    /// Two sizes: a tiny one that travels inside the update, and a sharp one through the shared folder where that works.
    private func loadPoster(_ item: NowPlayingItem) {
        guard posterKey != item.posterURL?.absoluteString else { return }
        posterKey = item.posterURL?.absoluteString
        poster = nil
        posterFile = nil
        guard let url = item.posterURL else { return }
        let key = posterKey
        Task {
            guard let i = await Self.patiently(key, { self.posterKey }, { await Pictures.shared.load(url) }) else { return }
            poster = await Task.detached { Self.packed(i, limit: 2300) }.value
            guard key == posterKey else { return }
            let name = "island-\(abs(url.absoluteString.hashValue)).jpg"
            if let file = PlayingAttributes.file(name), let d = Self.sized(i, 200).jpegData(compressionQuality: 0.8),
               (try? d.write(to: file, options: .atomic)) != nil {
                let dir = file.deletingLastPathComponent()
                for old in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] where old.hasPrefix("island-") && old != name {
                    try? FileManager.default.removeItem(at: dir.appendingPathComponent(old))
                }
                posterFile = name
            }
            NowPlayingCenter.shared.update(NowPlaying.shared.item)
        }
    }

    /// A Hebrew logo in place of the written title. Until it comes, or when there is only an English one, the text stays.
    private func loadLogo(_ item: NowPlayingItem) {
        let key = item.tmdbID.map { "\(item.isTV ? "tv" : "movie")-\($0)" }
        guard key != logoKey else { return }
        logoKey = key
        logoFile = nil
        guard let key, let id = item.tmdbID else { return }
        let m = MediaMatch(title: item.title, year: nil, type: item.isTV ? "series" : "movie", tmdb: id, imdb: nil, poster: nil, overview: nil)
        Task {
            guard let i = await Self.patiently(key, { self.logoKey }, { await TitleLogo.image(for: m) }), i.size.width > 0, i.size.height > 0 else { return }
            // At most 190 by 48 points, in the island's three pixels per point.
            let k = min(190 / i.size.width, 48 / i.size.height)
            let size = CGSize(width: (i.size.width * k).rounded(.up), height: (i.size.height * k).rounded(.up))
            let f = UIGraphicsImageRendererFormat()
            f.scale = 3
            f.opaque = false
            let name = "logo-\(key).png"
            let png = UIGraphicsImageRenderer(size: size, format: f).pngData { _ in i.draw(in: CGRect(origin: .zero, size: size)) }
            guard let file = PlayingAttributes.file(name), (try? png.write(to: file, options: .atomic)) != nil else { return }
            let dir = file.deletingLastPathComponent()
            for old in (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [] where old.hasPrefix("logo-") && old != name {
                try? FileManager.default.removeItem(at: dir.appendingPathComponent(old))
            }
            logoFile = name
            NowPlayingCenter.shared.update(NowPlaying.shared.item)
        }
    }

    /// The largest picture that fits in the few bytes an update may carry. JPEG, although HEIC needs half of it: the island
    /// can't always open HEIC, and then it is black.
    nonisolated private static func packed(_ i: UIImage, limit: Int) -> Data? {
        for width in [174, 150, 130, 112, 96, 80, 66, 54] as [CGFloat] {
            guard let cg = sized(i, width).cgImage else { continue }
            for q in [0.55, 0.42, 0.3] {
                let d = NSMutableData()
                guard let to = CGImageDestinationCreateWithData(d, "public.jpeg" as CFString, 1, nil) else { continue }
                CGImageDestinationAddImage(to, cg, [kCGImageDestinationLossyCompressionQuality: q] as CFDictionary)
                if CGImageDestinationFinalize(to), d.length <= limit { return d as Data }
            }
        }
        return nil
    }

    nonisolated private static func sized(_ i: UIImage, _ width: CGFloat) -> UIImage {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        let size = CGSize(width: width, height: width * 1.5)
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in i.draw(in: CGRect(origin: .zero, size: size)) }
    }
}

/// The last number of this phone's address in the home network, the same in every app on it. By it the remote and Popcorn know
/// through the TV that they are on one phone, and only one of them shows the island.
enum HomeNumber {
    static var mine: Int? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var next = list
        while let i = next?.pointee {
            next = i.ifa_next
            guard let a = i.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), String(cString: i.ifa_name) == "en0" else { continue }
            let ip = a.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            return Int(ip & 255)
        }
        return nil
    }
}
