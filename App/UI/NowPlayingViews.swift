import SwiftUI

/// Where the small poster sits on the screen: the launch show lands on it.
@MainActor
enum LandingSpot {
    private(set) static var frame: CGRect?
    private static var owner: UUID?

    static func set(_ f: CGRect, by id: UUID) { frame = f; owner = id }
    /// Only the one that reported last may clear it: an old strip can go after the new one came.
    static func clear(by id: UUID) { if owner == id { frame = nil } }
}

/// "מתנגן עכשיו" strip with poster. The ⓘ (and the tap) exist only when there is a synopsis.
struct NowPlayingBar: View {
    let item: NowPlayingItem
    @ObservedObject private var np = NowPlaying.shared
    @State private var showDetail = false
    @State private var naming = false
    @ObservedObject private var icons = PackageIcons.shared
    @State private var scrub: Scrub?
    @State private var spot = UUID()

    var body: some View {
        VStack(spacing: 0) {
            strip
                .opacity(scrub == nil ? 1 : 0)
                .overlay {
                    if let scrub { ScrubReadout(scrub: scrub).transition(.opacity) }
                }
                .animation(.easeOut(duration: 0.15), value: scrub == nil)
            if let p = np.playback {
                if item.isMusic { SongStrip(playback: p).transition(.opacity) } else { PlaybackStrip(playback: p, scrub: $scrub).transition(.opacity) }
            }
        }
        .glassKey(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .animation(.easeInOut(duration: 0.3), value: np.playback == nil)
        .sheet(isPresented: $showDetail) {
            NowPlayingDetail(item: item)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $naming) { WhatPlays() }
    }

    @ViewBuilder private var picture: some View {
        if item.posterURL == nil, let app = item.app, let i = icons.image(for: app) {
            Image(uiImage: i).resizable().aspectRatio(contentMode: .fit).padding(item.isMusic ? 0 : 2)
        } else if item.posterURL == nil, item.isMusic {
            Color(white: 0.15).overlay { Image(systemName: "music.note").foregroundStyle(.white.opacity(0.4)) }
        } else {
            Poster(url: item.posterURL)
        }
    }
    private var flat: Bool { item.isMusic || (item.posterURL == nil && item.app != nil) }

    private var strip: some View {
        Button { if item.hasInfo { showDetail = true } else { naming = true } } label: {
            HStack(spacing: 12) {
                picture
                    .frame(width: flat ? 56 : 48, height: flat ? 56 : 72)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { LandingSpot.set($0, by: spot) }
                    .onDisappear { LandingSpot.clear(by: spot) }
                VStack(alignment: .leading, spacing: 2) {
                    Text("מתנגן עכשיו")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                    Text(item.title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let sub = item.subtitle {
                        Text(sub)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(1)
                            .contentTransition(.opacity)
                    }
                }
                Spacer(minLength: 0)
                if item.hasInfo {
                    Image(systemName: "info.circle")
                        .font(.system(size: 18))
                        .foregroundStyle(.white.opacity(0.6))
                        .transition(.opacity)
                } else if item.nameless || item.picked {
                    Image(systemName: item.picked ? "pencil" : "magnifyingglass")
                        .font(.system(size: 17))
                        .foregroundStyle(.white.opacity(0.6))
                        .transition(.opacity)
                }
            }
            .padding(8)
            // The bar has empty space above its line; the larger poster uses some of it, so the card hardly grows.
            .padding(.bottom, np.playback == nil ? 0 : -6)
            .padding(.trailing, 6)
            .contentShape(Rectangle())
            .animation(.easeInOut(duration: 0.3), value: item)
        }
        .buttonStyle(TileStyle())
        .allowsHitTesting(item.hasInfo || item.nameless || item.picked)
    }
}

/// A song: where it is and how long it is. It is moved on the phone that plays it, so there is nothing to hold here.
private struct SongStrip: View {
    let playback: PlaybackPosition
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let at = playback.current
            VStack(spacing: 5) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18))
                        Capsule().fill(.white).frame(width: max(4, g.size.width * min(1, at / max(1, playback.duration))))
                    }
                }
                .frame(height: 4)
                HStack { Text(clock(at)); Spacer(); Text(clock(playback.duration)) }
                    .font(.system(size: 12, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.65))
            }
        }
        .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 10)
        .environment(\.layoutDirection, .leftToRight)          // as on every music player
        .accessibilityElement(children: .combine)
    }
    private func clock(_ t: Double) -> String { String(format: "%d:%02d", Int(t) / 60, Int(t) % 60) }
}

/// Netflix doesn't tell the TV what it plays. Here the owner does.
struct WhatPlays: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var found: [MediaMatch] = []
    @State private var busy = false
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            List {
                if busy, found.isEmpty { ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear) }
                ForEach(found) { m in
                    Button {
                        Haptics.click()
                        Task { await NowPlaying.shared.name(m) }
                        dismiss()
                    } label: {
                        HStack(spacing: 12) {
                            Poster(url: m.poster, points: 44).frame(width: 44, height: 66).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(m.title).font(.headline).foregroundStyle(.white)
                                Text([m.type == "series" ? "סדרה" : "סרט", m.year].compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                }
            }
            .safeAreaInset(edge: .top) {
                TextField("שם הסרט או הסדרה", text: $text)
                    .focused($typing).submitLabel(.search).autocorrectionDisabled()
                    .padding(.horizontal, 14).frame(height: 44)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(white: 0.16)))
                    .padding(.horizontal, 16).padding(.vertical, 8)
            }
            .navigationTitle("מה מתנגן?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("ביטול") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
        .onAppear { typing = true }
        .task(id: text) {
            let q = text.trimmingCharacters(in: .whitespaces)
            guard q.count > 1 else { found = []; return }
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            busy = true
            let r = await MediaLauncher.search(q)
            guard !Task.isCancelled else { return }
            found = Array(r.filter { $0.tmdb != nil }.prefix(15))
            busy = false
        }
    }
}

/// The bar is held: where it points, and how finely it moves.
struct Scrub: Equatable {
    var time: Double
    var step = 0

    static let names = ["גרירה רגילה · למטה לדיוק", "חצי מהירות", "רבע מהירות", "מדויק"]
    /// How far below the bar each finer step begins.
    static let starts: [CGFloat] = [36, 92, 148]
}

/// Large and above the bar, where the finger can't cover it.
private struct ScrubReadout: View {
    let scrub: Scrub

    var body: some View {
        let s = Int(scrub.time)
        VStack(spacing: 2) {
            Text(s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60))
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
            Text(Scrub.names[scrub.step])
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
                .contentTransition(.opacity)
                .animation(.easeOut(duration: 0.15), value: scrub.step)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// How far the movie got, how long is left and when it ends. Hold the bar for a moment to drag it;
/// pull the finger down for finer steps, as in Apple's player, Infuse and VLC.
private struct PlaybackStrip: View {
    let playback: PlaybackPosition
    @Binding var scrub: Scrub?                  // set while the bar is held
    @State private var last: CGFloat?
    @State private var gain: Double = 1
    @State private var moved = false
    @GestureState private var touching = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let at = scrub?.time ?? playback.current
            let left = max(0, playback.duration - at)
            VStack(spacing: 6) {
                bar(at / max(1, playback.duration))
                HStack {
                    Text(remaining(left))
                    Spacer()
                    Text("מסתיים ב־\(Self.hour.string(from: timeline.date.addingTimeInterval(left)))")
                }
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.65))
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
        .environment(\.layoutDirection, .rightToLeft)
        .accessibilityElement(children: .combine)
        // A call or a notification can cut the touch off; then nothing moves.
        .onChange(of: touching) { _, on in if !on { DispatchQueue.main.async { scrub = nil } } }
        .onDisappear { scrub = nil }
    }

    private static let hour: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateFormat = "HH:mm"
        return f
    }()

    /// Fills from right to left, so its end is right above "ends at".
    private func bar(_ part: Double) -> some View {
        GeometryReader { g in
            let held = scrub != nil
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule().fill(.white).frame(width: max(4, g.size.width * min(1, max(0, part))))
            }
            .frame(height: held ? 12 : 4)
            .frame(maxHeight: .infinity)
            .animation(.spring(response: 0.3, dampingFraction: 0.75), value: held)
            .contentShape(Rectangle())
            .gesture(hold(width: g.size.width))
        }
        .frame(height: 26)
    }

    private func hold(width: CGFloat) -> some Gesture {
        LongPressGesture(minimumDuration: 0.35, maximumDistance: 12)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .updating($touching) { _, on, _ in on = true }
            .onChanged { value in
                guard case .second(true, let drag) = value else { return }
                if scrub == nil {
                    last = nil
                    gain = 1
                    moved = false
                    scrub = Scrub(time: playback.current)
                    Haptics.strong()
                }
                guard let drag else { return }
                move(drag, width: width)
            }
            .onEnded { _ in
                guard let to = scrub?.time else { return }
                if moved { Task { await NowPlaying.shared.seek(to: to, remote: RemoteSession.shared) } }
                Haptics.tap()
                scrub = nil
            }
    }

    private func move(_ drag: DragGesture.Value, width: CGFloat) {
        let x = drag.location.x
        defer { last = x }
        guard let before = last, var now = scrub else { return }
        if abs(drag.translation.width) > 4 { moved = true }

        // The lines between the steps give a little on the way back, so they don't flicker.
        var step = 0
        for (i, start) in Scrub.starts.enumerated()
            where drag.location.y > start - (now.step > i ? 10 : 0) { step = i + 1 }
        if step != now.step {
            now.step = step
            Haptics.click()
        }

        let perPoint = playback.duration / Double(max(1, width))
        // The finest step is about a second per point, however long the movie is.
        let wanted = [1, 0.5, 0.25, min(0.12, 0.8 / max(0.1, perPoint))][step]
        gain += (wanted - gain) * 0.5
        // Relative to where the movie is, never a jump to the finger. Left is forward.
        let to = min(playback.duration, max(0, now.time - Double(x - before) * perPoint * gain))
        let notch: Double = step == 3 ? 10 : step == 0 ? 300 : 60
        if Int(to / notch) != Int(now.time / notch) { Haptics.tick() }
        now.time = to
        scrub = now
    }

    private func remaining(_ seconds: Double) -> String {
        let m = Int((seconds / 60).rounded(.up))
        if seconds < 60 { return "נותרה פחות מדקה" }
        if m < 60 { return "נותרו \(m) דק׳" }
        let h = m / 60, rest = m % 60
        let hours = h == 1 ? "שעה" : h == 2 ? "שעתיים" : "\(h) שעות"
        return (h == 1 ? "נותרה " : "נותרו ") + hours + (rest == 0 ? "" : " ו־\(rest) דק׳")
    }
}

struct NowPlayingDetail: View {
    let item: NowPlayingItem

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ZStack(alignment: .bottomLeading) {
                    Color.clear.frame(height: 200)
                        .overlay { Poster(url: item.backdropURL ?? item.posterURL) }
                        .clipped()
                        .overlay(LinearGradient(colors: [.clear, .black.opacity(0.9)], startPoint: .center, endPoint: .bottom))
                    HStack(alignment: .bottom, spacing: 14) {
                        Poster(url: item.posterURL, points: 92)
                            .frame(width: 92, height: 138)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .shadow(radius: 10)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title).font(.title2.bold()).foregroundStyle(.white)
                            if let o = item.originalTitle {
                                Text(o).font(.subheadline).foregroundStyle(.white.opacity(0.7))
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal)
                    .offset(y: 50)
                }
                .padding(.bottom, 50)

                VStack(alignment: .leading, spacing: 12) {
                    if let s = item.subtitle {
                        Text(s)
                            .font(.headline)
                            .foregroundStyle(.white)
                    }
                    HStack(spacing: 10) {
                        if let r = item.rating, r > 0 {
                            Label(String(format: "%.1f", r), systemImage: "star.fill")
                                .foregroundStyle(.yellow)
                        }
                        if let m = item.runtime, m > 0 { Text("\(m) דק׳") }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))

                    if !item.genres.isEmpty {
                        Text(item.genres.joined(separator: " · "))
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.6))
                    }

                    Text(item.overview ?? "אין תקציר זמין.")
                        .font(.body)
                        .foregroundStyle(.white.opacity(0.9))
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.opacity)
                        .animation(.easeInOut(duration: 0.3), value: item.overview)
                    if item.autoTranslated {
                        Text("תורגם אוטומטית מאנגלית").font(.caption).foregroundStyle(.white.opacity(0.45))
                    }
                }
                .padding(.horizontal)
            }
            .padding(.bottom, 30)
        }
        .background(Color.black)
        .preferredColorScheme(.dark)
    }
}

struct Poster: View {
    let url: URL?
    /// How wide it is shown. The picture is fetched sharp enough for that on this screen, whatever size the address names.
    var points: CGFloat = 0

    var bare = false                // nothing but a dark place until the picture is here

    @State private var loaded: (url: URL, image: UIImage)?

    private static let sizes = [185, 342, 500, 780]
    static func sized(_ url: URL?, _ size: Int) -> URL? {
        url.flatMap { URL(string: $0.absoluteString.replacingOccurrences(of: "/w\\d+/", with: "/w\(size)/", options: .regularExpression)) }
    }
    private func sized(_ size: Int) -> URL? { Self.sized(url, size) }
    /// The very picture that a poster of this width will ask for.
    @MainActor static func address(_ url: URL?, _ points: CGFloat) -> URL? {
        guard let url, url.absoluteString.contains("image.tmdb.org/t/p/w") else { return url }
        let need = points * UIScreen.main.scale
        return sized(url, sizes.first { CGFloat($0) >= need * 0.95 } ?? 780)
    }
    private var needed: Int? {
        guard points > 0, let url, url.absoluteString.contains("image.tmdb.org/t/p/w") else { return nil }
        let need = points * UIScreen.main.scale
        return Self.sizes.first { CGFloat($0) >= need * 0.95 } ?? 780
    }
    private var sharp: URL? { needed.flatMap(sized) ?? url }

    /// What can be drawn right now: the picture itself, or a larger one that was shown elsewhere.
    private var ready: UIImage? {
        if let l = loaded, l.url == sharp { return l.image }
        if let i = Pictures.shared.ready(sharp) { return i }
        if let n = needed {
            for s in Self.sizes where s > n { if let i = Pictures.shared.ready(sized(s)) { return i } }
        }
        if let l = loaded { return l.image }            // the previous one stays until the new one is here
        // The same one, less sharp, is better than an empty place.
        guard let url, url.absoluteString.contains("image.tmdb.org/t/p/w") else { return nil }
        for s in [780, 500, 342, 300, 185] { if let i = Pictures.shared.ready(sized(s)) { return i } }
        return nil
    }

    var body: some View {
        ZStack {
            if let ready {
                Image(uiImage: ready).resizable().aspectRatio(contentMode: .fill).contentTransition(.opacity).transition(.opacity)
            } else {
                Color(white: 0.15)
                if !bare { Image(systemName: "film").foregroundStyle(.white.opacity(0.3)) }
            }
        }
        .task(id: sharp) {
            guard let target = sharp, loaded?.url != target else { return }
            // The net may be gone for a moment. As long as it is on the page, it is asked for again.
            var found = await Pictures.shared.load(target), wait = 1.0
            while found == nil, !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                if Task.isCancelled { return }
                wait = min(12, wait * 1.8)
                found = await Pictures.shared.load(target)
            }
            guard let i = found, !Task.isCancelled else { return }
            if ready == nil { withAnimation(.easeOut(duration: 0.2)) { loaded = (target, i) } } else { loaded = (target, i) }
        }
    }
}
