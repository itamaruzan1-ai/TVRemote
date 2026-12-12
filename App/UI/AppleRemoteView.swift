import SwiftUI

/// Layout that copies Apple's iPhone remote (touch area with media row,
/// play/pause · big back · TV buttons; volume on the phone's side buttons).
struct AppleRemoteView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var remote: RemoteSession
    var openShortcuts: () -> Void

    /// Used when the TV doesn't report its volume level.
    @State private var localLevel = 7

    private let surface = Color(white: 0.13)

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
    private let key = Color(white: 0.2)

    var body: some View {
        VStack(spacing: 22) {
            ZStack(alignment: .bottom) {
                TouchPad(onMove: { remote.press($0) },
                         onSelect: { remote.press(.center) },
                         onLongStart: { remote.press(.center, .startLong) },
                         onLongEnd: { remote.press(.center, .endLong) },
                         fill: surface,
                         cornerRadius: 34)

                HStack(spacing: 0) {
                    VolumeBar(level: volumeLevel,
                              up: { changeVolume(+1) },
                              down: { changeVolume(-1) })
                        .frame(width: 176, height: 44)
                    Spacer(minLength: 8)
                    mini("gobackward.10", .rewind)
                    mini("goforward.10", .fastForward)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .padding(.horizontal, 20)

            HStack(spacing: 22) {
                round("playpause.fill", 80, 26) { remote.press(.playPause) }
                round("chevron.left", 124, 42) { remote.press(.back) }
                round("house.fill", 80, 26) { remote.press(.home) }
            }

            if store.appleShortcuts {
                ShortcutsStrip(onEdit: openShortcuts)
                    .frame(height: store.showShortcutsTitle ? 104 : 80)
                    .padding(.horizontal, 18)
                    .environment(\.layoutDirection, .rightToLeft)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .opacity(remote.isConnected ? 1 : 0.4)
        .allowsHitTesting(remote.isConnected)
    }

    private func mini(_ symbol: String, _ k: Key) -> some View {
        PressButton(repeats: k == .rewind || k == .fastForward, action: { remote.press(k) }) { pressed in
            Image(systemName: symbol)
                .font(.system(size: 21, weight: .regular))
                .foregroundStyle(.white.opacity(pressed ? 1 : 0.75))
                .frame(width: 44, height: 44)
                .scaleEffect(pressed ? 0.88 : 1)
        }
    }

    private func round(_ symbol: String, _ size: CGFloat, _ glyph: CGFloat, _ action: @escaping () -> Void) -> some View {
        PressButton(action: action) { pressed in
            ZStack {
                Circle().fill(pressed ? Theme.buttonPressed : key)
                Image(systemName: symbol)
                    .font(.system(size: glyph, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: size, height: size)
            .scaleEffect(pressed ? 0.94 : 1)
        }
        .frame(width: size, height: size)
    }
}

/// Horizontal volume control: − on the left, + on the right, level bar 0–15.
struct VolumeBar: View {
    let level: Int
    let up: () -> Void
    let down: () -> Void
    private let fillColor = Color(red: 0.42, green: 0.56, blue: 0.58)

    var body: some View {
        GeometryReader { g in
            let frac = CGFloat(min(15, max(0, level))) / 15
            ZStack(alignment: .leading) {
                Capsule().fill(Color(white: 0.22))
                Rectangle()
                    .fill(fillColor)
                    .frame(width: g.size.width * frac)
                    .animation(.easeOut(duration: 0.2), value: level)

                // segment ticks
                HStack(spacing: 0) {
                    ForEach(1..<15, id: \.self) { _ in
                        Spacer(minLength: 0)
                        Rectangle().fill(Color.black.opacity(0.18)).frame(width: 1, height: g.size.height * 0.3)
                    }
                    Spacer(minLength: 0)
                }

                HStack(spacing: 0) {
                    side("minus", down)
                    Spacer(minLength: 0)
                    HStack(spacing: 5) {
                        Text("VOL").font(.system(size: 12, weight: .bold))
                        Text("\(level)").font(.system(size: 17, weight: .bold, design: .rounded)).monospacedDigit()
                    }
                    .foregroundStyle(.white.opacity(0.85))
                    .allowsHitTesting(false)
                    Spacer(minLength: 0)
                    side("plus", up)
                }
            }
            .clipShape(Capsule())
        }
    }

    private func side(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        PressButton(repeats: true, action: action) { pressed in
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 48)
                .frame(maxHeight: .infinity)
                .background(Color.white.opacity(pressed ? 0.15 : 0))
        }
        .frame(width: 48)
    }
}
