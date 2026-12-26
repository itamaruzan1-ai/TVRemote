import SwiftUI

/// Starting a title on the TV: asks when something else is on, then runs the popcorn show
/// until it really plays.
@MainActor
final class PlayFlow: ObservableObject {
    enum Phase { case working, playing, opened, failed }

    @Published var asking: MediaMatch?
    @Published var showing: MediaMatch?
    @Published private(set) var phase: Phase = .working
    @Published private(set) var finished = 0        // grows when a title was started and the show is over
    private(set) var lastStarted: MediaMatch?
    private var run = 0

    func ask(_ m: MediaMatch) {
        if NowPlaying.shared.item == nil { start(m) } else { asking = m }
    }

    func start(_ m: MediaMatch) {
        run += 1
        let mine = run
        phase = .working
        setShowing(m)
        Haptics.strong()
        Task {
            let began = Date()
            let ok = await MediaLauncher.play(m)
            if ok {
                MovieLibrary.shared.addFavorite(m)      // next time Siri knows it by name
                RecentTitles.shared.add(m)
                lastStarted = m
            }
            var plays = false
            if ok, Store.shared.useADB, let host = Store.shared.defaultDevice?.host {
                plays = await ADB.shared.nuvioIsPlaying(host: host)
            }
            let rest = 2.4 - Date().timeIntervalSince(began)      // never just a flash
            if rest > 0 { try? await Task.sleep(nanoseconds: UInt64(rest * 1_000_000_000)) }
            guard mine == run else { return }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { phase = ok ? (plays ? .playing : .opened) : .failed }
            guard ok else { return }
            Haptics.strong()
            try? await Task.sleep(nanoseconds: 1_700_000_000)
            guard mine == run else { return }
            hide()
            finished += 1
        }
    }

    /// Closes the show; whatever was sent to the TV goes on.
    func hide() {
        run += 1
        setShowing(nil)
    }

    private func setShowing(_ m: MediaMatch?) {
        var t = Transaction()
        t.disablesAnimations = true         // the show fades by itself instead of sliding up
        withTransaction(t) { showing = m }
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
                    }
                }
            }
            .fullScreenCover(item: $flow.showing) { m in
                LaunchShow(match: m, flow: flow).presentationBackground(.clear)
            }
            .onChange(of: flow.finished) { _, _ in onFinish() }
    }
}

/// Popcorn pops out of the bucket around the poster while the TV gets ready.
private struct LaunchShow: View {
    let match: MediaMatch
    @ObservedObject var flow: PlayFlow
    @State private var shown = false
    @State private var shake = false
    @State private var start = Date()

    private var line: String {
        switch flow.phase {
        case .working: return "מכינים את הפופקורן…"
        case .playing: return "מתחיל! צפייה נעימה"
        case .opened: return "נפתח ב-Nuvio"
        case .failed: return "הסטרימר לא עונה"
        }
    }

    var body: some View {
        ZStack {
            Color.black.opacity(shown ? 0.92 : 0).ignoresSafeArea()
            RadialGradient(colors: [Color(red: 0.75, green: 0.1, blue: 0.12).opacity(0.5), .clear],
                           center: .init(x: 0.5, y: 0.4), startRadius: 10, endRadius: 380)
                .ignoresSafeArea()
                .opacity(shown ? 1 : 0)

            if flow.phase != .failed { PopcornStorm(start: start).ignoresSafeArea().opacity(shown ? 1 : 0) }

            VStack(spacing: 22) {
                Spacer()
                Poster(url: match.poster)
                    .frame(width: 180, height: 270)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.25)))
                    .shadow(color: .black.opacity(0.7), radius: 30, y: 14)
                    .scaleEffect(shown ? (flow.phase == .playing ? 1.08 : 1) : 0.3)
                    .rotation3DEffect(.degrees(shown ? 0 : 70), axis: (x: 0, y: 1, z: 0))
                VStack(spacing: 8) {
                    Text(match.title).font(.title2.bold()).multilineTextAlignment(.center)
                    Text(line).font(.headline).foregroundStyle(.white.opacity(0.7)).contentTransition(.opacity)
                }
                .foregroundStyle(.white)
                .opacity(shown ? 1 : 0)
                Spacer()
                if flow.phase == .failed {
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
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    Text("🍿")
                        .font(.system(size: 130))
                        .rotationEffect(.degrees(shake ? 4 : -4), anchor: .bottom)
                        .offset(y: shown ? 0 : 260)
                        .onTapGesture { Haptics.click() }
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 24)
        }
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
        .preferredColorScheme(.dark)
        .onAppear {
            start = Date()
            withAnimation(.spring(response: 0.6, dampingFraction: 0.68)) { shown = true }
            withAnimation(.easeInOut(duration: 0.11).repeatForever(autoreverses: true)) { shake = true }
        }
    }

    private func close() {
        withAnimation(.easeOut(duration: 0.2)) { shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { flow.hide() }
    }
}

/// Every kernel follows a simple throw: up from the bucket, spread sideways, fall back down.
private struct PopcornStorm: View {
    let start: Date

    private func random(_ i: Int, _ salt: Double) -> Double {
        let v = sin(Double(i) * 12.9898 + salt * 78.233) * 43758.5453
        return v - v.rounded(.down)
    }

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { ctx, size in
                let t = timeline.date.timeIntervalSince(start) - 0.35
                let kernels = (0..<3).compactMap { ctx.resolveSymbol(id: $0) }
                guard kernels.count == 3 else { return }
                for i in 0..<42 {
                    let period = 1.9 + 0.9 * random(i, 1)
                    let local = t - 1.6 * random(i, 2)
                    guard local > 0 else { continue }
                    let turn = Int(local / period)
                    let s = local - Double(turn) * period
                    let seed = i + turn * 97
                    let up = size.height * (0.95 + 0.55 * random(seed, 3))
                    let gravity = size.height * 1.35
                    let y = size.height - 150 - up * s + 0.5 * gravity * s * s
                    guard y < size.height + 40 else { continue }
                    let x = size.width * (0.5 + (random(seed, 4) - 0.5) * 0.75 * s)
                    var c = ctx
                    c.translateBy(x: x, y: y)
                    c.rotate(by: .degrees(360 * (random(seed, 5) - 0.5) * 3 * s))
                    let scale = 0.7 + 0.7 * random(seed, 6)
                    c.scaleBy(x: scale, y: scale)
                    c.draw(kernels[seed % 3], at: .zero)
                }
            } symbols: {
                ForEach(0..<3, id: \.self) { Kernel(kind: $0).tag($0) }
            }
        }
        .allowsHitTesting(false)
        .environment(\.layoutDirection, .leftToRight)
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
