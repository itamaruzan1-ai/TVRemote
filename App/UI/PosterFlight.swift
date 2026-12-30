import CryptoKit
import SwiftUI

/// Pictures that were already shown, ready at once: no blank moment when the same poster appears elsewhere.
/// Three places, one after another: the memory, a folder on the phone, and the net. The memory is not emptied when the app is left, only when the
/// phone asks for it, and what began to load is finished also when its poster was scrolled away meanwhile.
final class Pictures: @unchecked Sendable {
    static let shared = Pictures()
    private let lock = NSLock()
    private var memory: [URL: (image: UIImage, cost: Int, used: Int)] = [:]
    private var weight = 0, tick = 0
    private var coming: [URL: Task<UIImage?, Never>] = [:]
    private static let most = 230 << 20

    /// A connection that died while the app was away is given up soon.
    private let net: URLSession = {
        let c = URLSessionConfiguration.default
        c.urlCache = nil
        c.timeoutIntervalForRequest = 12
        c.httpMaximumConnectionsPerHost = 10
        return URLSession(configuration: c)
    }()
    /// A few that are always there, from the first moment: the icons of the services.
    private var kept: [String: UIImage] = [:]
    private let folder = URL.applicationSupportDirectory.appendingPathComponent("icons", isDirectory: true)
    private let disk = URL.cachesDirectory.appendingPathComponent("posters", isDirectory: true)

    init() {
        for f in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            if let i = UIImage(contentsOfFile: f.path) { kept[f.lastPathComponent] = i }
        }
        try? FileManager.default.createDirectory(at: disk, withIntermediateDirectories: true)
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil) { [weak self] _ in self?.lighten(to: Self.most / 4) }
        let disk = disk
        Task.detached(priority: .background) {
            // The store that was here before, and what is too much in this one.
            try? FileManager.default.removeItem(at: URL.cachesDirectory.appendingPathComponent("pictures"))
            let keys: Set<URLResourceKey> = [.contentAccessDateKey, .fileSizeKey]
            var all = ((try? FileManager.default.contentsOfDirectory(at: disk, includingPropertiesForKeys: Array(keys))) ?? []).compactMap { f in
                (try? f.resourceValues(forKeys: keys)).map { (f, $0.contentAccessDate ?? .distantPast, $0.fileSize ?? 0) }
            }
            var sum = all.reduce(0) { $0 + $1.2 }
            guard sum > 600 << 20 else { return }
            all.sort { $0.1 < $1.1 }
            for f in all where sum > 400 << 20 { try? FileManager.default.removeItem(at: f.0); sum -= f.2 }
        }
    }
    private static func name(_ url: URL) -> String { url.pathComponents.suffix(2).joined(separator: "-") }
    private func file(_ url: URL) -> URL {
        disk.appendingPathComponent(SHA256.hash(data: Data(url.absoluteString.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined())
    }

    @MainActor func keep(_ urls: [URL]) async {
        for u in urls where kept[Self.name(u)] == nil {
            guard let (d, r) = try? await net.data(from: u), (r as? HTTPURLResponse)?.statusCode == 200, let i = UIImage(data: d) else { continue }
            kept[Self.name(u)] = i
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? d.write(to: folder.appendingPathComponent(Self.name(u)))
        }
    }

    func ready(_ url: URL?) -> UIImage? {
        guard let url else { return nil }
        let found: UIImage? = lock.withLock {
            guard let m = memory[url] else { return nil }
            tick += 1
            memory[url]?.used = tick
            return m.image
        }
        return found ?? (kept.isEmpty ? nil : kept[Self.name(url)])
    }
    private func put(_ i: UIImage, _ url: URL) {
        let cost = Int(i.size.width * i.scale * i.size.height * i.scale * 4)
        let heavy = lock.withLock {
            tick += 1
            if let old = memory[url] { weight -= old.cost }
            memory[url] = (i, cost, tick)
            weight += cost
            return weight > Self.most
        }
        if heavy { lighten(to: Self.most * 3 / 4) }
    }
    /// Those that weren't seen for the longest time go first.
    private func lighten(to: Int) {
        lock.withLock {
            for (u, m) in memory.sorted(by: { $0.value.used < $1.value.used }) where weight > to {
                memory[u] = nil
                weight -= m.cost
            }
        }
    }

    @discardableResult
    func load(_ url: URL) async -> UIImage? {
        if let i = ready(url) { return i }
        // Whoever asks for the same one waits for the same one.
        let job = lock.withLock {
            if let c = coming[url] { return c }
            let t = Task.detached(priority: .userInitiated) { [self] in
                let i = await fetch(url)
                if let i { put(i, url) }
                lock.withLock { coming[url] = nil }
                return i
            }
            coming[url] = t
            return t
        }
        return await job.value
    }
    private func fetch(_ url: URL) async -> UIImage? {
        let f = file(url)
        if let d = try? Data(contentsOf: f), let raw = UIImage(data: d) { return await raw.byPreparingForDisplay() ?? raw }
        guard let (d, r) = try? await net.data(from: url), (r as? HTTPURLResponse)?.statusCode ?? 200 == 200, let raw = UIImage(data: d) else { return nil }
        try? d.write(to: f, options: .atomic)
        return await raw.byPreparingForDisplay() ?? raw
    }

    /// Those that will be seen in a moment: a few at a time, so that the ones that are looked at now come first.
    func ahead(_ urls: [URL]) {
        let urls = urls.filter { ready($0) == nil }
        guard !urls.isEmpty else { return }
        Task.detached(priority: .utility) { [self] in
            await withTaskGroup(of: Void.self) { g in
                var rest = urls[...]
                for _ in 0..<4 { if let u = rest.popFirst() { g.addTask { await self.load(u) } } }
                while await g.next() != nil { if let u = rest.popFirst() { g.addTask { await self.load(u) } } }
            }
        }
    }
}

/// The wide picture of every title that was on some list: its page needn't ask for it first.
final class Backdrops: @unchecked Sendable {
    static let shared = Backdrops()
    private let lock = NSLock()
    private var paths: [String: String] = [:]
    func note(_ id: String, _ path: String?) {
        guard let path, !path.isEmpty else { return }
        lock.withLock { paths[id] = path }
    }
    func url(_ id: String, _ size: Int = 780) -> URL? { lock.withLock { paths[id] }.flatMap { URL(string: "https://image.tmdb.org/t/p/w\(size)\($0)") } }
}

/// Where a poster is on the screen, asked only when it is needed (nothing is measured while scrolling).
@MainActor
enum Spots {
    private final class Weak { weak var view: UIView?; init(_ v: UIView) { view = v } }
    private static var views: [String: Weak] = [:]

    fileprivate static func set(_ v: UIView, _ id: String) {
        if views.count > 400 { views = views.filter { $0.value.view != nil } }
        views[id] = Weak(v)
    }

    static func frame(_ id: String) -> CGRect? {
        guard let v = views[id]?.view, v.window != nil, v.bounds.width > 0 else { return nil }
        return v.convert(v.bounds, to: nil)
    }
}

struct SpotProbe: UIViewRepresentable {
    let id: String
    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = .clear
        Spots.set(v, id)
        return v
    }
    func updateUIView(_ v: UIView, context: Context) { Spots.set(v, id) }
}

private struct FlyingSpotKey: EnvironmentKey { static let defaultValue: String? = nil }
extension EnvironmentValues {
    /// The poster that left its place and is now the open page.
    var flyingSpot: String? {
        get { self[FlyingSpotKey.self] }
        set { self[FlyingSpotKey.self] = newValue }
    }
}

private struct SpotModifier: ViewModifier {
    let id: String
    @Environment(\.flyingSpot) private var flying
    func body(content: Content) -> some View {
        content.opacity(flying == id ? 0 : 1).background(SpotProbe(id: id))
    }
}

extension View {
    /// A place a poster can fly from and come back to.
    func spot(_ id: String) -> some View { modifier(SpotModifier(id: id)) }
}

/// The poster on its way. Animatable, so that it also rises and settles between the two places.
private struct Flyer: View, Animatable {
    let trip: FlightPage.Trip
    let from: CGRect
    let to: CGRect
    let root: CGPoint
    var p: CGFloat

    var animatableData: CGFloat {
        get { p }
        set { p = newValue }
    }

    var body: some View {
        let lift = max(0, sin(min(1, max(0, p)) * .pi))
        let w = (from.width + (to.width - from.width) * p) * (1 + 0.05 * lift)
        GeometryReader { _ in
            Poster(url: trip.match.poster, points: trip.points)
                .frame(width: max(1, w), height: max(1, w * 1.5))
                .clipShape(RoundedRectangle(cornerRadius: max(0, trip.corner + (10 - trip.corner) * p), style: .continuous))
                .shadow(color: .black.opacity(0.3 + 0.35 * Double(lift)), radius: 10 + 16 * lift, y: 5 + 9 * lift)
                .position(x: from.midX + (to.midX - from.midX) * p - root.x,
                          y: from.midY + (to.midY - from.midY) * p - root.y)
        }
        .ignoresSafeArea()
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(false)
    }
}

/// The page of a title, over everything: its poster flies here from where it was tapped, and back.
private struct TouchKey: UIViewRepresentable {
    let action: () -> Void

    final class Control: UIControl {
        var action: () -> Void = {}
        @objc func tapped() { action() }
    }

    func makeUIView(context: Context) -> Control {
        let c = Control()
        c.backgroundColor = .clear
        c.action = action
        c.addTarget(c, action: #selector(Control.tapped), for: .touchUpInside)
        return c
    }

    func updateUIView(_ c: Control, context: Context) { c.action = action }
}

struct FlightPage: View {
    struct Trip: Equatable {
        let match: MediaMatch
        let source: String
        let corner: CGFloat
        let points: CGFloat         // the width it was shown at, so the very same picture flies
    }

    let trip: Trip
    let busy: Bool
    let play: (MediaMatch, Episode?) -> Void
    let closed: () -> Void

    @State private var p: CGFloat = 0               // 0 on the shelf, 1 in the page
    @State private var landed = false
    @State private var from: CGRect?
    @State private var to: CGRect?
    @State private var leaving = false
    @State private var pull: CGFloat = 0

    @State private var next: Trip?                  // one of "more like this", over this page
    @State private var who: PersonPage.Visit?       // or one of its actors
    private var covered: Bool { next != nil || who != nil }

    private var page: String { "title.page." + trip.source }
    private var poster: String { "title.poster." + trip.source }

    var body: some View {
        ZStack {
            // Its gestures are its own: what lies over it is beside it and not in it.
            ZStack {
                ZStack {
                    Color(white: 0.09)
                    Ambient(url: trip.match.poster)
                }
                .ignoresSafeArea()
                .opacity(min(1, p * 1.6))
                TitlePage(match: trip.match, busy: busy, posterSpot: poster, posterVisible: landed,
                          pulling: { v in withAnimation(v == 0 ? .spring(response: 0.35, dampingFraction: 0.8) : nil) { pull = v } },
                          pulledDown: close,
                          another: { m, place in
                              guard !covered, !leaving else { return }
                              Haptics.tick()
                              next = Trip(match: m, source: place, corner: 12, points: Pad.size(115))
                          }, person: { v in
                              guard !covered, !leaving else { return }
                              Haptics.tick()
                              who = v
                          }, play: { play(trip.match, $0) })
                    .environment(\.flyingSpot, next?.source ?? who?.source)
                    .opacity(max(0, (p - 0.25) / 0.75))
                    .offset(y: (1 - p) * 26)
                BackKey(action: close).opacity(p)
                if !landed, let from {
                    Flyer(trip: trip, from: from, to: to ?? from, root: Spots.frame(page)?.origin ?? .zero, p: p)
                }
            }
            .background(SpotProbe(id: page).ignoresSafeArea())
            .scaleEffect(1 - 0.07 * pull)
            .swipeBack(moved: { v in withAnimation(v == 0 ? .spring(response: 0.4, dampingFraction: 0.85) : nil) { pull = v } }, close)
            .allowsHitTesting(!covered)
            .accessibilityHidden(covered)
            if let n = next {
                AnyView(FlightPage(trip: n, busy: busy, play: play, closed: { next = nil })).id(n.source)
            }
            if let w = who {
                AnyView(PersonPage(visit: w, busy: busy, play: play, closed: { who = nil })).id(w.source)
            }
        }
        .onAppear(perform: open)
    }

    private func open() {
        from = Spots.frame(trip.source)
        if from == nil { landed = true }
        // The page has to be laid out once before it can tell where its poster is.
        DispatchQueue.main.async {
            DispatchQueue.main.async {
                // The page waits 26 points lower until it opens.
                to = Spots.frame(poster)?.offsetBy(dx: 0, dy: -26)
                withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) { p = 1 } completion: { if !leaving { landed = true } }
            }
        }
    }

    private func close() {
        guard !leaving, !covered else { return }
        leaving = true
        Haptics.tick()
        from = Spots.frame(trip.source)                 // its shelf may have moved meanwhile
        if let now = Spots.frame(poster), landed { to = now }
        landed = from == nil                            // nowhere to fly to: just fade
        withAnimation(.spring(response: 0.44, dampingFraction: 0.88)) { p = 0 } completion: { closed() }
    }
}

/// The way back, at the top of a page that lies over another.
struct BackKey: View {
    let action: () -> Void

    var body: some View {
        VStack {
            HStack {
                Image(systemName: "chevron.backward")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .glassKey(Circle())
                    // The bar of the page behind has keys in this very place and took the touches.
                    // A real UIKit control lies above it.
                    .overlay { TouchKey(action: action).padding(-8) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("חזרה")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { action() }
                Spacer()
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
    }
}
