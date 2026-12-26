import SwiftUI

/// Where the small poster sits on the screen: the launch show lands on it.
@MainActor
enum LandingSpot { static var frame: CGRect? }

/// "מתנגן עכשיו" strip with poster. The ⓘ (and the tap) exist only when there is a synopsis.
struct NowPlayingBar: View {
    let item: NowPlayingItem
    @ObservedObject private var np = NowPlaying.shared
    @State private var showDetail = false

    var body: some View {
        VStack(spacing: 0) {
            strip
            if let p = np.playback {
                PlaybackStrip(playback: p).transition(.opacity)
            }
        }
        .glassKey(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .animation(.easeInOut(duration: 0.3), value: np.playback == nil)
        .sheet(isPresented: $showDetail) {
            NowPlayingDetail(item: item)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    private var strip: some View {
        Button { showDetail = true } label: {
            HStack(spacing: 12) {
                Poster(url: item.posterURL)
                    .frame(width: 40, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { LandingSpot.frame = $0 }
                    .onDisappear { LandingSpot.frame = nil }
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
                }
            }
            .padding(8)
            .padding(.trailing, 6)
            .contentShape(Rectangle())
            .animation(.easeInOut(duration: 0.3), value: item)
        }
        .buttonStyle(TileStyle())
        .allowsHitTesting(item.hasInfo)
    }
}

/// How far the movie got, how long is left and when it ends. Hold the bar for a moment to drag it.
private struct PlaybackStrip: View {
    let playback: PlaybackPosition
    @State private var target: Double?          // set while the bar is held
    @State private var last: CGFloat?
    @State private var steps: [(time: Date, length: Double)] = []       // of the finger, the last tenth of a second
    @State private var fine = true              // slow finger: seconds; quick finger: the whole movie
    @State private var gain: Double = 0
    @State private var moved = false
    @GestureState private var touching = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let at = target ?? playback.current
            let left = max(0, playback.duration - at)
            VStack(spacing: 6) {
                bar(at / max(1, playback.duration))
                HStack {
                    if target != nil {
                        Text(clock(at, seconds: fine)).font(.system(size: fine ? 17 : 15, weight: .bold)).foregroundStyle(.white)
                    } else {
                        Text(remaining(left))
                    }
                    Spacer()
                    Text("מסתיים ב־\(timeline.date.addingTimeInterval(left).formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "he_IL"))))")
                }
                .font(.system(size: 12, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.65))
                .frame(height: 20)
            }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
        .environment(\.layoutDirection, .rightToLeft)
        .accessibilityElement(children: .combine)
    }

    /// Fills from right to left, so its end is right above "ends at".
    private func bar(_ part: Double) -> some View {
        GeometryReader { g in
            let held = target != nil
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.18))
                Capsule().fill(.white).frame(width: max(4, g.size.width * min(1, max(0, part))))
            }
            .frame(height: held ? (fine ? 14 : 8) : 4)
            .frame(maxHeight: .infinity)
            .animation(.spring(response: 0.3, dampingFraction: 0.75), value: held)
            .contentShape(Rectangle())
            .gesture(hold(width: g.size.width))
            // A call or a notification can cut the touch off; then nothing moves.
            .onChange(of: touching) { _, on in if !on { DispatchQueue.main.async { target = nil } } }
        }
        .frame(height: 26)
    }

    private func hold(width: CGFloat) -> some Gesture {
        LongPressGesture(minimumDuration: 0.35, maximumDistance: 12)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .updating($touching) { _, on, _ in on = true }
            .onChanged { value in
                guard case .second(true, let drag) = value else { return }
                if target == nil {
                    target = playback.current
                    moved = false
                    last = nil
                    steps = []
                    fine = true
                    gain = 0
                    Haptics.strong()
                }
                guard let drag else { return }
                if abs(drag.translation.width) > 4 { moved = true }
                let x = drag.location.x
                defer { last = x }
                guard let before = last, let now = target else { return }
                let dx = Double(x - before)
                var recent = steps.filter { drag.time.timeIntervalSince($0.time) < 0.1 }
                recent.append((drag.time, abs(dx)))
                steps = recent
                let speed = recent.reduce(0) { $0 + $1.length } / 0.1       // points per second
                // Two clear gears, with room between them so it doesn't flicker.
                if fine && speed > 170 {
                    withAnimation(.easeOut(duration: 0.15)) { fine = false }
                    Haptics.tick()
                } else if !fine && speed < 75 {
                    withAnimation(.easeOut(duration: 0.15)) { fine = true }
                    Haptics.tap()
                }
                let perPoint = playback.duration / Double(max(1, width))
                let slow = min(1, 0.8 / max(0.1, perPoint))                 // about a second per point, in any length
                var wanted = fine ? min(1, slow * (1 + 3 * min(1, speed / 170))) : 1
                let away = abs(drag.translation.height)                     // further from the bar is slower, like Apple's
                if away > 200 { wanted *= 0.25 } else if away > 100 { wanted *= 0.5 }
                gain = gain == 0 ? wanted : gain + (wanted - gain) * 0.45
                // Relative to where the movie is, never a jump to the finger. Left is forward.
                let to = min(playback.duration, max(0, now - dx * perPoint * gain))
                let notch: Double = fine ? 10 : 300                         // a tick every 10 seconds, or every 5 minutes
                if Int(to / notch) != Int(now / notch) { Haptics.tick() }
                target = to
            }
            .onEnded { _ in
                guard let to = target else { return }
                if moved { Task { await NowPlaying.shared.seek(to: to, remote: RemoteSession.shared) } }
                Haptics.tap()
                target = nil
            }
    }

    private func remaining(_ seconds: Double) -> String {
        let m = Int((seconds / 60).rounded(.up))
        if seconds < 60 { return "נותרה פחות מדקה" }
        if m < 60 { return "נותרו \(m) דק׳" }
        let h = m / 60, rest = m % 60
        let hours = h == 1 ? "שעה" : h == 2 ? "שעתיים" : "\(h) שעות"
        return (h == 1 ? "נותרה " : "נותרו ") + hours + (rest == 0 ? "" : " ו־\(rest) דק׳")
    }

    /// Seconds appear only when they can really be chosen.
    private func clock(_ t: Double, seconds: Bool) -> String {
        let s = Int(t)
        if playback.duration < 3600 { return String(format: "%d:%02d", s / 60, s % 60) }
        return seconds ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 3600, s / 60 % 60)
    }
}

struct NowPlayingDetail: View {
    let item: NowPlayingItem

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ZStack(alignment: .bottomLeading) {
                    Poster(url: item.backdropURL ?? item.posterURL)
                        .frame(height: 200)
                        .frame(maxWidth: .infinity)
                        .clipped()
                        .overlay(LinearGradient(colors: [.clear, .black.opacity(0.9)], startPoint: .center, endPoint: .bottom))
                    HStack(alignment: .bottom, spacing: 14) {
                        Poster(url: item.posterURL)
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
    var body: some View {
        AsyncImage(url: url) { img in
            img.resizable().aspectRatio(contentMode: .fill)
        } placeholder: {
            ZStack {
                Color(white: 0.15)
                Image(systemName: "film").foregroundStyle(.white.opacity(0.3))
            }
        }
    }
}
