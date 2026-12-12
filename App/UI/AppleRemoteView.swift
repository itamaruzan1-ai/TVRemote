import SwiftUI

/// Layout that copies Apple's iPhone remote (touch area with media row,
/// play/pause · big back · TV buttons; volume on the phone's side buttons).
struct AppleRemoteView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var remote: RemoteSession
    var openShortcuts: () -> Void

    private let surface = Color(white: 0.13)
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

                HStack {
                    mini("gobackward.10", .rewind)
                    Spacer()
                    mini("info.circle", .info)
                    Spacer()
                    mini("captions.bubble", .captions)
                    Spacer()
                    mini("goforward.10", .fastForward)
                }
                .padding(.horizontal, 26)
                .padding(.bottom, 16)
            }
            .padding(.horizontal, 20)

            HStack(spacing: 22) {
                round("playpause.fill", 80, 26) { remote.press(.playPause) }
                round("chevron.left", 124, 42) { remote.press(.back) }
                round("tv", 80, 26) { remote.press(.home) }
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
