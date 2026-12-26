import SwiftUI

/// Starting a title on the TV: asks when something else is on, then runs the popcorn show
/// until it really plays.
@MainActor
final class PlayFlow: ObservableObject {
    enum Phase { case working, playing, opened, noSource, failed }

    @Published var asking: MediaMatch?
    @Published var showing: MediaMatch?
    @Published private(set) var phase: Phase = .working
    @Published private(set) var note: String?
    @Published private(set) var leaving = false
    @Published private(set) var finished = 0        // grows when a title was started and the show is over
    private(set) var lastStarted: MediaMatch?
    private var run = 0

    /// `always`: also when nothing would be interrupted (a poster tap is easy to make by mistake).
    func ask(_ m: MediaMatch, always: Bool = false) {
        if NowPlaying.shared.item == nil && !always { start(m) } else { asking = m }
    }

    func start(_ m: MediaMatch) {
        run += 1
        let mine = run
        phase = .working
        note = nil
        setShowing(m)
        Haptics.strong()
        Task {
            let began = Date()
            let result = await MediaLauncher.play(m) { [weak self] text in
                guard let self, mine == self.run else { return }
                withAnimation(.easeOut(duration: 0.25)) { self.note = text }
            }
            let ok = result != .failed
            if ok {
                MovieLibrary.shared.addFavorite(m)      // next time Siri knows it by name
                RecentTitles.shared.add(m)
                lastStarted = m
            }
            let rest = 2.4 - Date().timeIntervalSince(began)      // never just a flash
            if rest > 0 { try? await Task.sleep(nanoseconds: UInt64(rest * 1_000_000_000)) }
            guard mine == run else { return }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) {
                switch result {
                case .playing: phase = .playing
                case .opened: phase = .opened
                case .noSource: phase = .noSource
                case .failed: phase = .failed
                }
            }
            guard ok else { return }
            Haptics.strong()
            if result == .playing {
                // The screen is fully covered now, so what is under it can be put in order:
                // the remote with the new title. The show itself lands there and closes.
                Task { await NowPlaying.shared.refresh(remote: RemoteSession.shared) }
                try? await Task.sleep(nanoseconds: 700_000_000)
                guard mine == run else { return }
                finished += 1
            } else {
                try? await Task.sleep(nanoseconds: result == .noSource ? 3_500_000_000 : 1_000_000_000)
                guard mine == run else { return }
                finished += 1
                try? await Task.sleep(nanoseconds: 400_000_000)
                guard mine == run else { return }
                leaving = true
            }
        }
    }

    /// A tap during the ending: straight to the remote.
    func skip() {
        guard showing != nil else { return }
        finished += 1
        leaving = true
    }

    /// Closes the show; whatever was sent to the TV goes on.
    func hide() {
        run += 1
        setShowing(nil)
    }

    private func setShowing(_ m: MediaMatch?) {
        leaving = false
        if let m {
            if showing?.id != m.id { ShowWindow.present(LaunchShow(match: m, flow: self)) }
        } else {
            ShowWindow.close()
        }
        showing = m
    }
}

/// The show has its own window, above every sheet: the sheet that started it can close unseen
/// while the poster is still on its way to the remote.
@MainActor
private enum ShowWindow {
    private static var window: UIWindow?

    static func present<V: View>(_ view: V) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return }
        let host = UIHostingController(rootView: view)
        host.view.backgroundColor = .clear
        let w = UIWindow(windowScene: scene)
        w.windowLevel = .alert
        w.backgroundColor = .clear
        w.overrideUserInterfaceStyle = .dark
        w.rootViewController = host
        w.isHidden = false
        window = w
    }

    static func close() {
        window?.isHidden = true
        window = nil
    }
}

extension View {
    func playFlow(_ flow: PlayFlow, onFinish: @escaping () -> Void) -> some View {
        modifier(PlayFlowPresenter(flow: flow, onFinish: onFinish))
    }
}

private struct PlayFlowPresenter: ViewModifier {
    @ObservedObject var flow: PlayFlow
    let onFinish: () -> Void

    func body(content: Content) -> some View {
        content
            .actionCard(isPresented: Binding(get: { flow.asking != nil }, set: { if !$0 { flow.asking = nil } })) {
                if let m = flow.asking {
                    ConfirmCard(title: "להפעיל את \(m.title)?",
                                message: NowPlaying.shared.item.map { "\($0.title) ייעצר" },
                                confirm: "הפעלה",
                                onConfirm: { flow.asking = nil; flow.start(m) },
                                onCancel: { flow.asking = nil }) {
                        Poster(url: m.poster)
                            .frame(width: 84, height: 126)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
                            .background { PopcornPop().frame(width: 330, height: 250) }
                    }
                }
            }
            .onChange(of: flow.finished) { _, _ in onFinish() }
    }
}

/// The poster as a picture, so it can be turned and resized without loading again. Small first, then sharp.
@MainActor
private final class PosterArt: ObservableObject {
    @Published private(set) var image: UIImage?

    func load(_ url: URL?) async {
        guard let url, image == nil else { return }
        await fetch(url)
        let sharp = url.absoluteString.replacingOccurrences(of: "/w\\d+/", with: "/w780/", options: .regularExpression)
        if let big = URL(string: sharp), big != url { await fetch(big) }
    }

    private func fetch(_ url: URL) async {
        guard let (d, _) = try? await URLSession.shared.data(from: url), let i = UIImage(data: d) else { return }
        image = await i.byPreparingForDisplay() ?? i
    }
}

/// Popcorn bursts out from behind the poster and piles up below while the TV gets ready.
/// When the movie really plays, the poster turns once, grows, and lands on "now playing" in the remote.
private struct LaunchShow: View {
    let match: MediaMatch
    @ObservedObject var flow: PlayFlow
    @StateObject private var art = PosterArt()
    @State private var shown = false
    @State private var start = Date()
    @State private var finale: Date?
    @State private var landing: Landing?

    private struct Landing { let date: Date; let spot: CGRect? }

    private var line: String {
        switch flow.phase {
        case .working: return flow.note ?? "מפעיל בטלוויזיה…"
        case .playing: return "מתחיל! צפייה נעימה"
        case .opened: return "נפתח ב-Nuvio"
        case .noSource: return "לא מצאתי מקור שעובד. אפשר לבחור מקור ידנית בטלוויזיה."
        case .failed: return "הסטרימר לא עונה"
        }
    }

    var body: some View {
        GeometryReader { g in
            TimelineView(.animation(minimumInterval: 1.0 / 60)) { timeline in
                scene(g.size, timeline.date)
            }
        }
        .ignoresSafeArea()
        .environment(\.layoutDirection, .leftToRight)
        .contentShape(Rectangle())
        .onTapGesture { if finale != nil { flow.skip() } }
        .overlay(alignment: .bottom) { if flow.phase == .failed { failure } }
        .overlay(alignment: .topTrailing) {
            if flow.phase == .working {
                Button { close() } label: {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 42, height: 42)
                        .background(Circle().fill(.white.opacity(0.14)))
                }
                .padding(20)
                .opacity(shown ? 1 : 0)
                .accessibilityLabel("הסתרה")
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .opacity(shown || flow.phase == .working ? 1 : 0)
        .preferredColorScheme(.dark)
        .task { await art.load(match.poster) }
        .task(id: start) { await popHaptics() }
        .onChange(of: flow.phase) { _, p in
            if p == .working { start = Date() }         // another try
            if p == .playing { Task { await ending() } }
        }
        .onChange(of: flow.leaving) { _, on in if on { close() } }
        .onAppear {
            start = Date()
            withAnimation(.spring(response: 0.6, dampingFraction: 0.75)) { shown = true }
        }
    }

    private var failure: some View {
        VStack(spacing: 14) {
            Text("הוא כבוי או לא על אותה רשת Wi‑Fi. הדלק אותו ונסה שוב.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                CardButton(title: "ניסיון נוסף", primary: true) { flow.start(match) }
                CardButton(title: "סגירה") { close() }
            }
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 24)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: the scene

    private static func clamp(_ x: Double) -> Double { min(1, max(0, x)) }
    private static func smooth(_ x: Double) -> Double { x * x * (3 - 2 * x) }
    private static func ease(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }
    private static func mix(_ a: Double, _ b: Double, _ p: Double) -> Double { a + (b - a) * p }

    @ViewBuilder
    private func scene(_ size: CGSize, _ now: Date) -> some View {
        let w = Double(size.width), h = Double(size.height)
        let e = finale.map { now.timeIntervalSince($0) } ?? -1
        let turn = Self.clamp((e - 0.1) / 1.0)
        let grow = Self.smooth(turn)
        let land = Self.ease(Self.clamp((landing.map { now.timeIntervalSince($0.date) } ?? 0) / 0.6))
        let spot = landing?.spot
        // Always the whole poster, always inside the screen.
        let big = min(w * 0.82, h * 0.6 / 1.5) * (1 + 0.03 * Self.clamp((e - 1.1) / 0.8))
        let grown = Self.mix(180, big, grow)
        let width = spot.map { Self.mix(grown, Double($0.width), land) } ?? grown
        let x = spot.map { Self.mix(w / 2, Double($0.midX), land) } ?? w / 2
        let middle = Self.mix(h * 0.42, h / 2, grow)
        let y = spot.map { Self.mix(middle, Double($0.midY), land) } ?? middle
        let corner = Self.mix(Self.mix(20, 26, grow), 7, spot == nil ? 0 : land)
        let cover = 1 - Self.clamp(land * 1.25)

        ZStack {
            Color.black.opacity((e > 0 ? Self.mix(0.92, 1, Self.clamp(e / 0.3)) : 0.92) * cover)
            RadialGradient(colors: [Color(red: 0.75, green: 0.1, blue: 0.12).opacity(0.5), .clear],
                           center: .init(x: 0.5, y: 0.4), startRadius: 10, endRadius: 380)
                .opacity((1 - Self.clamp((e - 0.2) / 0.8)) * cover)
            if finale != nil { backdrop.opacity(Self.clamp((e - 0.2) / 0.8) * cover) }

            if flow.phase != .failed && e < 1.3 {
                PopcornStorm(start: start, stop: finale, front: false, now: now, origin: h * 0.42)
                    .opacity(1 - Self.clamp((e - 0.4) / 0.8))
            }

            VStack(spacing: 8) {
                Text(match.title).font(.title2.bold())
                Text(line).font(.headline).foregroundStyle(.white.opacity(0.7))
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .frame(width: max(0, w - 56), height: 130, alignment: .top)
            .position(x: w / 2, y: h * 0.42 + 135 + 22 + 65)
            .opacity(1 - Self.clamp(e / 0.25))

            poster(width: width, corner: corner, turn: turn)
                .shadow(color: .black.opacity(0.6 * (1 - land)), radius: 30, y: 14)
                .position(x: x, y: y)
                .opacity(spot == nil ? 1 - land : 1)

            if flow.phase != .failed && e < 0.8 {
                PopcornStorm(start: start, stop: finale, front: true, now: now, origin: h * 0.42)
                    .opacity(1 - Self.clamp(e / 0.6))
            }
        }
        .scaleEffect(shown ? 1 : 0.92)
        .opacity(shown ? 1 : 0)
    }

    /// The poster itself, blurred and dark, fills the screen behind it.
    @ViewBuilder
    private var backdrop: some View {
        if let i = art.image {
            Color.black.overlay {
                Image(uiImage: i).resizable().aspectRatio(contentMode: .fill).blur(radius: 55, opaque: true)
            }
            .overlay(Color.black.opacity(0.5))
            .clipped()
            .drawingGroup()
        }
    }

    private func poster(width: Double, corner: Double, turn: Double) -> some View {
        let angle = 360 * Self.ease(turn)
        // The back shows the same picture, never a mirrored one.
        let seen = angle > 270 ? angle - 360 : angle > 90 ? angle - 180 : angle
        return ZStack {
            Color(white: 0.15)
            if let i = art.image {
                Image(uiImage: i).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "film").font(.system(size: 34)).foregroundStyle(.white.opacity(0.3))
            }
        }
        .frame(width: width, height: width * 1.5)
        .overlay {
            // A soft band of light crosses the poster while it turns, like on a glossy card.
            if turn > 0 && turn < 1 {
                LinearGradient(colors: [.clear, .white.opacity(0.3), .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: width * 0.55, height: width * 2.2)
                    .rotationEffect(.degrees(20))
                    .offset(x: Self.mix(-1.3, 1.3, turn) * width)
                    .blendMode(.plusLighter)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(.white.opacity(0.22), lineWidth: 0.7))
        .rotation3DEffect(.degrees(seen), axis: (x: 0, y: 1, z: 0), perspective: 0.35)
    }

    // MARK: timing

    /// Turn and grow, a short look, and down to the small poster in the remote. About two seconds.
    private func ending() async {
        finale = Date()
        try? await Task.sleep(nanoseconds: 1_250_000_000)
        var spot: CGRect?
        for _ in 0..<8 {                // the remote may still be learning what plays
            if let item = NowPlaying.shared.item, item.tmdbID == match.tmdb || item.title == match.title, LandingSpot.frame != nil {
                try? await Task.sleep(nanoseconds: 350_000_000)     // its strip slides in first
                spot = LandingSpot.frame
                break
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        guard !flow.leaving else { return }
        landing = Landing(date: Date(), spot: spot)
        try? await Task.sleep(nanoseconds: 620_000_000)
        guard !flow.leaving else { return }
        Haptics.tap()
        flow.hide()
    }

    /// Light taps with the bursts, fading away after a few seconds.
    private func popHaptics() async {
        let began = Date()
        for wave in 0..<14 {
            let wait = 0.35 + PopcornStorm.time(ofWave: wave) - Date().timeIntervalSince(began)
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
            if PopcornStorm.glassCount(wave) > 0 {
                // A firmer touch when one reaches the glass.
                Task {
                    try? await Task.sleep(nanoseconds: UInt64(PopcornStorm.glassFlight * 1_000_000_000))
                    if flow.phase == .working, flow.showing != nil { Haptics.pop(0.9 * exp(-Double(wave) * 0.1)) }
                }
            }
            for _ in 0..<3 {
                guard !Task.isCancelled, flow.phase == .working, flow.showing != nil else { return }
                Haptics.pop(0.6 * exp(-Double(wave) * 0.13))
                try? await Task.sleep(nanoseconds: 45_000_000)
            }
        }
    }

    private func close() {
        withAnimation(.easeOut(duration: 0.2)) { shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { flow.hide() }
    }
}

/// Kernels fly out in bursts from behind the poster. Each one falls to its own place in the pile and
/// stays there; `front` draws only a few large ones that pass close to the glass.
private struct PopcornStorm: View {
    let start: Date
    let stop: Date?
    let front: Bool
    let now: Date
    let origin: Double

    private static let perWave = 15

    /// Every 0.3 s for six seconds, then calmer.
    static func time(ofWave w: Int) -> Double { w < 20 ? Double(w) * 0.3 : 6 + Double(w - 20) * 0.7 }
    private static func waves(until t: Double) -> Int { t < 0 ? 0 : t < 6 ? Int(t / 0.3) + 1 : 21 + Int((t - 6) / 0.7) }

    private func random(_ i: Int, _ salt: Double) -> Double {
        let v = sin(Double(i) * 12.9898 + salt * 78.233) * 43758.5453
        return v - v.rounded(.down)
    }

    var body: some View {
        Canvas { ctx, size in
            let t = now.timeIntervalSince(start) - 0.35
            let last = stop.map { $0.timeIntervalSince(start) - 0.35 } ?? .infinity
            let kernels = (0..<3).compactMap { ctx.resolveSymbol(id: $0) }
            let large = (3..<6).compactMap { ctx.resolveSymbol(id: $0) }
            guard kernels.count == 3, large.count == 3, t > 0 else { return }
            let waves = Self.waves(until: min(t, last))
            if front {
                near(ctx, size, t, last, waves, kernels)
                atGlass(ctx, size, t, last, waves, large)
            } else { pile(ctx, size, t, last, waves, kernels) }
        } symbols: {
            ForEach(0..<3, id: \.self) { Kernel(kind: $0).tag($0) }
            // The same kernels drawn large, so they stay sharp when they come close.
            ForEach(0..<3, id: \.self) { Kernel(kind: $0).scaleEffect(4).frame(width: 160, height: 160).tag($0 + 3) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    static let glassFlight = 0.8
    /// Two in each of the first bursts, later one in every other burst.
    static func glassCount(_ wave: Int) -> Int { wave < 5 ? 2 : wave % 2 == 0 ? 1 : 0 }

    /// Kernels that fly straight at you: slow and small at first, then suddenly huge, out of focus, and gone.
    private func atGlass(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double, _ last: Double, _ waves: Int,
                         _ large: [GraphicsContext.ResolvedSymbol]) {
        for wave in max(0, waves - 5)..<max(waves, 0) {
            for n in 0..<Self.glassCount(wave) {
                let seed = wave * 7 + n * 3
                let launch = Self.time(ofWave: wave) + 0.03 + Double(n) * 0.12
                let p = (t - launch) / Self.glassFlight
                guard p > 0, p < 1, launch <= last else { continue }
                let z = 1 - 0.93 * p                                // distance left to the glass
                let near = 1 / z
                let angle = 2 * Double.pi * random(seed, 21)
                let reach = size.width * (0.03 + 0.035 * random(seed, 22))
                var c = ctx
                c.translateBy(x: size.width / 2 + cos(angle) * reach * (near - 1),
                              y: origin + sin(angle) * reach * 1.3 * (near - 1) - 40 * sin(p * .pi))
                c.rotate(by: .degrees((random(seed, 23) - 0.5) * 500 * p))
                let scale = 0.62 * near / 4
                c.scaleBy(x: scale, y: scale)
                c.opacity = min(1, p / 0.12) * min(1, (1 - p) / 0.1)
                if near > 4 { c.addFilter(.blur(radius: min(9, (near - 4) * 1.1))) }
                c.draw(large[seed % 3], at: .zero)
            }
        }
    }

    private func pile(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double, _ last: Double, _ waves: Int,
                      _ kernels: [GraphicsContext.ResolvedSymbol]) {
        let gravity = size.height * 1.6
        let perRow = max(12, Int(size.width / 23))
        let count = waves * Self.perWave
        for i in max(0, count - 400)..<max(count, 0) {
            let launch = Self.time(ofWave: i / Self.perWave) + Double(i % Self.perWave) * 0.018
            let s = t - launch
            guard s > 0, launch <= last else { continue }
            let across = random(i, 4)
            let mound = 0.5 + 0.5 * sin(across * .pi)               // higher in the middle
            let to = CGPoint(x: 10 + (size.width - 20) * across,
                             y: size.height - 8 - (Double(min(i / perRow, 9)) * 17 + 8 * random(i, 7)) * mound)
            let flight = 1.15 + 0.5 * random(i, 1)
            let u = min(s, flight)
            let up = (origin - to.y + 0.5 * gravity * flight * flight) / flight
            var y = origin - up * u + 0.5 * gravity * u * u
            let landed = s - flight
            if landed > 0, landed < 0.24 { y -= 7 * sin(landed / 0.24 * .pi) }      // one small bounce
            var c = ctx
            c.translateBy(x: size.width / 2 + (to.x - size.width / 2) * u / flight, y: y)
            c.rotate(by: .degrees(1080 * (random(i, 5) - 0.5) * u))
            let far = i % 4 == 0                                    // some are small and further away
            let scale = far ? 0.5 + 0.15 * random(i, 6) : 0.8 + 0.45 * random(i, 6)
            c.scaleBy(x: scale, y: scale)
            if far { c.opacity = 0.8 }
            c.draw(kernels[i % 3], at: .zero)
        }
    }

    private func near(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double, _ last: Double, _ waves: Int,
                      _ kernels: [GraphicsContext.ResolvedSymbol]) {
        for wave in max(0, waves - 8)..<max(waves, 0) {
            let launch = Self.time(ofWave: wave) + 0.05
            let s = t - launch
            guard s > 0, s < 1.9, launch <= last else { continue }
            let side = wave % 2 == 0 ? 1.0 : -1.0
            let y = origin - size.height * (0.85 + 0.25 * random(wave, 11)) * s + 0.5 * size.height * 1.5 * s * s
            var c = ctx
            c.translateBy(x: size.width / 2 + side * size.width * (0.18 + 0.2 * random(wave, 12)) * s, y: y)
            c.rotate(by: .degrees(side * 220 * s))
            let scale = 1.2 + 1.3 * min(1, s / 0.9)                 // comes closer
            c.scaleBy(x: scale, y: scale)
            c.opacity = min(1, s / 0.18)
            c.draw(kernels[wave % 3], at: .zero)
        }
    }
}

/// One small burst from behind the poster on the question card, then it is quiet.
private struct PopcornPop: View {
    @State private var start = Date()
    @State private var done = false

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: done)) { timeline in
            Canvas { ctx, size in
                let t = timeline.date.timeIntervalSince(start) - 0.22
                let kernels = (0..<3).compactMap { ctx.resolveSymbol(id: $0) }
                guard kernels.count == 3, t < 1.5 else { return }
                for i in 0..<16 {
                    let s = t - Double(i % 5) * 0.04
                    guard s > 0 else { continue }
                    let side = (Double(i) + 0.5) / 16 * 2 - 1           // fans out evenly, left to right
                    let up = 250 + Double((i * 37) % 90)
                    var c = ctx
                    c.translateBy(x: size.width / 2 + side * 190 * s, y: size.height / 2 - up * s + 330 * s * s)
                    c.rotate(by: .degrees(side * 260 * s))
                    let scale = 0.55 + Double((i * 53) % 40) / 100
                    c.scaleBy(x: scale, y: scale)
                    c.opacity = min(1, max(0, (1.25 - s) / 0.35))
                    c.draw(kernels[i % 3], at: .zero)
                }
            } symbols: {
                ForEach(0..<3, id: \.self) { Kernel(kind: $0).tag($0) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            start = Date()
            try? await Task.sleep(nanoseconds: 1_900_000_000)
            done = true
        }
    }
}

private struct Kernel: View {
    let kind: Int

    var body: some View {
        let cream = Color(red: 1, green: 0.96, blue: 0.82)
        let butter = Color(red: 1, green: 0.84, blue: 0.45)
        ZStack {
            Circle().fill(butter).frame(width: 15, height: 15).offset(x: 1, y: 3)
            Circle().fill(cream).frame(width: 16, height: 16).offset(x: -7, y: -2)
            Circle().fill(cream).frame(width: kind == 1 ? 18 : 14, height: kind == 1 ? 18 : 14).offset(x: 6, y: -5)
            if kind != 2 { Circle().fill(cream).frame(width: 13, height: 13).offset(x: 0, y: -9) }
            Circle().fill(butter.opacity(0.7)).frame(width: 6, height: 6).offset(x: kind == 0 ? 2 : -3, y: 0)
        }
        .frame(width: 40, height: 40)
    }
}
