import SwiftUI

/// Layout that copies Apple's iPhone remote (touch area with media row,
/// play/pause · big back · TV buttons; volume on the phone's side buttons).
struct AppleRemoteView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var remote: RemoteSession
    var openShortcuts: () -> Void

    /// Used when the TV doesn't report its volume level.
    @State private var localLevel = 7

    @ObservedObject private var np = NowPlaying.shared

    private var volumeLevel: Int {
        if let v = remote.volume, v.max > 0 {
            return Int((Double(v.level) * 15 / Double(v.max)).rounded())
        }
        return localLevel
    }

    private func changeVolume(_ d: Int) {
        remote.press(d > 0 ? .volUp : .volDown)
        localLevel = min(15, max(0, volumeLevel + d))
    }
    private var k: CGFloat { CGFloat(store.buttonScale) }
    private var watching: Bool { np.item != nil }

    private enum MainKey: Int, Identifiable {
        case play, back
        var id: Int { rawValue }
    }

    var body: some View {
        VStack(spacing: 22 * k) {
            HStack(spacing: 12) {
                if store.appleVolume == .side {
                    VolumeBar(level: volumeLevel, vertical: true,
                              up: { changeVolume(+1) }, down: { changeVolume(-1) },
                              muted: remote.volume?.muted ?? false, mute: { remote.press(.mute) })
                        .frame(width: 58 * k)
                        .frame(maxHeight: 300 * k)
                }
                ZStack(alignment: .bottom) {
                    TouchPad(onMove: { remote.press($0) },
                             onSelect: { remote.press(.center) },
                             onLongStart: { remote.press(.center, .startLong) },
                             onLongEnd: { remote.press(.center, .endLong) },
                             fill: Theme.surface,
                             cornerRadius: 34)

                    HStack(spacing: 6 * k) {
                        if store.appleVolume == .bar {
                            VolumeBar(level: volumeLevel,
                                      up: { changeVolume(+1) },
                                      down: { changeVolume(-1) },
                                      muted: remote.volume?.muted ?? false,
                                      mute: { remote.press(.mute) })
                                .frame(width: 170 * k, height: 46 * k)
                        }
                        Spacer(minLength: 8)
                        EpisodeKey(k: k, back: true, tap: { remote.press(np.item?.isMusic == true ? .previous : .rewind) },
                                   hold: { Task { await np.previousEpisode(remote: remote) } })
                        EpisodeKey(k: k, back: false, tap: { remote.press(np.item?.isMusic == true ? .next : .fastForward) },
                                   hold: { Task { await np.nextEpisode(remote: remote) } })
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 14)
                }
                .overlay {
                    if let banner = np.nextBanner {
                        NextEpisodeBanner(text: banner.text, back: banner.back)
                            .transition(.scale(scale: 0.7).combined(with: .opacity))
                    }
                }
                .animation(.spring(response: 0.4, dampingFraction: 0.7), value: np.nextBanner)
            }
            .padding(.horizontal, 20)

            // While something is on, play/pause is what the thumb needs: it takes the big middle key.
            HStack(spacing: 22 * k) {
                ForEach(watching ? [MainKey.back, .play] : [.play, .back]) { key in
                    let big = (key == .play) == watching
                    switch key {
                    case .play:
                        PlayPauseKey(size: (big ? 124 : 80) * k, glyph: (big ? 44 : 26) * k) {
                            let now = NowPlaying.shared
                            if watching && now.item != nil && Store.shared.useADB {
                                now.setPlaying(!now.isPlaying, remote: remote)
                            } else {
                                remote.press(.playPause)
                                now.playPausePressed(remote: remote)
                            }
                        }
                    case .back:
                        round("chevron.left", (big ? 124 : 80) * k, (big ? 42 : 27) * k) { remote.press(.back) }
                    }
                }
                round("house.fill", 80 * k, 26 * k) { remote.press(.home) }
            }
            .frame(height: 124 * k)
            .animation(.spring(response: 0.45, dampingFraction: 0.82), value: watching)

            if store.appleShortcuts {
                ShortcutsStrip(onEdit: openShortcuts)
                    .frame(height: store.showShortcutsTitle ? 104 : 80)
                    .padding(.horizontal, 18)
                    .environment(\.layoutDirection, .rightToLeft)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .opacity(remote.looksConnected ? 1 : 0.4)
        .allowsHitTesting(remote.looksConnected)
    }

    private func round(_ symbol: String, _ size: CGFloat, _ glyph: CGFloat, _ action: @escaping () -> Void) -> some View {
        PressButton(action: action) { pressed in
            Image(systemName: symbol)
                .font(.system(size: glyph, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .glassKey(Circle(), pressed: pressed)
            .scaleEffect(pressed ? 0.94 : 1)
        }
        .frame(width: size, height: size)
    }
}

/// Volume control with a 0–15 level bar. Horizontal: − left, + right. Vertical: + top, − bottom.
struct VolumeBar: View {
    let level: Int
    var vertical = false
    let up: () -> Void
    let down: () -> Void
    var muted = false
    var mute: () -> Void = {}
    private let fillColor = Color(red: 0.42, green: 0.56, blue: 0.58)

    var body: some View {
        GeometryReader { g in
            let frac = CGFloat(min(15, max(0, level))) / 15
            let m = min(g.size.width, g.size.height)
            ZStack(alignment: vertical ? .bottom : .leading) {
                RoundedRectangle(cornerRadius: m / 2, style: .continuous).fill(Color(white: 0.22))
                Rectangle()
                    .fill(fillColor)
                    .frame(width: vertical ? nil : g.size.width * frac,
                           height: vertical ? g.size.height * frac : nil)
                    .animation(.easeOut(duration: 0.2), value: level)

                let layout = vertical ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
                layout {
                    side(vertical ? "plus" : "minus", vertical ? up : down, m)
                    Spacer(minLength: 0)
                    // Hold the middle to mute.
                    PressButton(longDelay: 1.0, action: {}, longStart: mute) { pressed in
                        VStack(spacing: 0) {
                            if muted {
                                Image(systemName: "speaker.slash.fill").font(.system(size: 20, weight: .bold))
                                    .transition(.scale.combined(with: .opacity))
                            } else {
                                Text("VOL").font(.system(size: 12, weight: .bold))
                                Text("\(level)").font(.system(size: 18, weight: .bold, design: .rounded)).monospacedDigit()
                                    .contentTransition(.numericText())
                            }
                        }
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(minWidth: 44, maxHeight: vertical ? nil : .infinity)
                        .scaleEffect(pressed ? 0.8 : 1)
                        .animation(.easeOut(duration: pressed ? 1.0 : 0.2), value: pressed)
                        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: muted)
                        .animation(.easeOut(duration: 0.15), value: level)
                    }
                    Spacer(minLength: 0)
                    side(vertical ? "minus" : "plus", vertical ? down : up, m)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: m / 2, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: m / 2, style: .continuous)
                    .strokeBorder(Color.red, lineWidth: level == 0 ? 1.5 : 0)
            )
            .animation(.easeOut(duration: 0.2), value: level == 0)
        }
    }

    private func side(_ symbol: String, _ action: @escaping () -> Void, _ m: CGFloat) -> some View {
        PressButton(repeats: true, action: action) { pressed in
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: vertical ? nil : max(44, m * 1.05), height: vertical ? max(44, m * 1.05) : nil)
                .frame(maxWidth: vertical ? .infinity : nil, maxHeight: vertical ? nil : .infinity)
                .background(Color.white.opacity(pressed ? 0.15 : 0))
        }
    }
}

/// Play ↔ pause: shows pause while the TV is playing, and morphs between the two.
struct PlayPauseKey: View {
    let size: CGFloat
    let glyph: CGFloat
    let action: () -> Void
    @ObservedObject private var np = NowPlaying.shared

    var body: some View {
        PressButton(action: action) { pressed in
            Image(systemName: np.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: glyph, weight: .semibold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .animation(.spring(response: 0.35, dampingFraction: 0.65), value: np.isPlaying)
                .frame(width: size, height: size)
                .glassKey(Circle(), pressed: pressed)
            .scaleEffect(pressed ? 0.94 : 1)
        }
        .frame(width: size, height: size)
    }
}

/// ±10 seconds on a tap; hold for the next/previous episode – a ring fills while holding.
struct EpisodeKey: View {
    let k: CGFloat
    let back: Bool
    let tap: () -> Void
    let hold: () -> Void
    @State private var fired = false

    var body: some View {
        PressButton(longDelay: 0.7, action: tap, longStart: {
            fired = true
            hold()
        }, longEnd: {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { fired = false }
        }) { pressed in
            Image(systemName: fired ? (back ? "backward.end.fill" : "forward.end.fill") : (back ? "gobackward.10" : "goforward.10"))
                .font(.system(size: 28 * k, weight: .regular))
                .foregroundStyle(.white.opacity(pressed ? 1 : 0.8))
                .contentTransition(.symbolEffect(.replace))
                .animation(.spring(response: 0.3, dampingFraction: 0.6), value: fired)
                .frame(width: 54 * k, height: 54 * k)
                .background(Circle().fill(Color.white.opacity(pressed ? 0.14 : 0)))
                .overlay {
                    Circle()
                        .trim(from: 0, to: pressed ? 1 : 0)
                        .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .scaleEffect(x: back ? -1 : 1)
                        .opacity(pressed ? 1 : 0)
                        .animation(pressed ? .linear(duration: 0.55).delay(0.15) : .easeOut(duration: 0.15), value: pressed)
                }
                .scaleEffect(fired ? 1.15 : (pressed ? 0.94 : 1))
        }
    }
}

struct NextEpisodeBanner: View {
    let text: String
    var back = false
    @State private var slide = false

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: back ? "backward.end.fill" : "forward.end.fill")
                .font(.system(size: 34, weight: .semibold))
                .offset(x: slide ? 7 : -7)
                .animation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true), value: slide)
            Text(text).font(.system(size: 17, weight: .semibold))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
        .glassKey(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .environment(\.layoutDirection, .rightToLeft)
        .allowsHitTesting(false)
        .onAppear { slide = true }
    }
}
