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
            // The movie is on: get out of the way.
            try? await Task.sleep(nanoseconds: result == .noSource ? 3_500_000_000 : 1_000_000_000)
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
                            .background { PopcornPop().frame(width: 330, height: 250) }
                    }
                }
            }
            .fullScreenCover(item: $flow.showing) { m in
                LaunchShow(match: m, flow: flow).presentationBackground(.clear)
            }
            .onChange(of: flow.finished) { _, _ in onFinish() }
    }
}

/// Popcorn bursts out from behind the poster and piles up below while the TV gets ready.
private struct LaunchShow: View {
    let match: MediaMatch
    @ObservedObject var flow: PlayFlow
    @State private var shown = false
    @State private var start = Date()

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
                    Text(line).font(.headline).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.7)).contentTransition(.opacity)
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
        .onChange(of: flow.phase) { _, p in if p == .working { start = Date() } }     // another try
        .onAppear {
            start = Date()
            withAnimation(.spring(response: 0.6, dampingFraction: 0.68)) { shown = true }
        }
    }

    private func close() {
        withAnimation(.easeOut(duration: 0.2)) { shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { flow.hide() }
    }
}

/// Every kernel is thrown once from behind the poster to its own place in the pile, and stays there.
/// The pile keeps growing for as long as the TV takes: quickly at first, then a kernel now and then.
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
                let from = CGPoint(x: size.width / 2, y: size.height / 2 - 45)
                let gravity = size.height * 1.6
                let perRow = max(12, Int(size.width / 23))
                for i in 0..<320 {
                    let s = t - (i < 50 ? Double(i) * 0.07 : 3.5 + Double(i - 50) * 0.35)
                    guard s > 0 else { break }
                    let across = random(i, 4)
                    let mound = 0.5 + 0.5 * sin(across * .pi)       // higher in the middle
                    let to = CGPoint(x: size.width * across,
                                     y: size.height - 8 - (Double(min(i / perRow, 9)) * 17 + 8 * random(i, 7)) * mound)
                    let flight = 1.25 + 0.4 * random(i, 1)
                    let u = min(s, flight)
                    let up = (from.y - to.y + 0.5 * gravity * flight * flight) / flight
                    var y = from.y - up * u + 0.5 * gravity * u * u
                    let landed = s - flight
                    if landed > 0, landed < 0.24 { y -= 7 * sin(landed / 0.24 * .pi) }      // one small bounce
                    let x = from.x + (to.x - from.x) * u / flight
                    var c = ctx
                    c.translateBy(x: x, y: y)
                    c.rotate(by: .degrees(1080 * (random(i, 5) - 0.5) * u))
                    let scale = 0.8 + 0.4 * random(i, 6)
                    c.scaleBy(x: scale, y: scale)
                    c.draw(kernels[i % 3], at: .zero)
                }
            } symbols: {
                ForEach(0..<3, id: \.self) { Kernel(kind: $0).tag($0) }
            }
        }
        .allowsHitTesting(false)
        .environment(\.layoutDirection, .leftToRight)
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
