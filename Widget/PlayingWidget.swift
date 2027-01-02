import ActivityKit
import AppIntents
import SwiftUI
import UIKit
import WidgetKit

@main
struct TVRemoteWidgets: WidgetBundle {
    var body: some Widget {
        PlayingLiveActivity()
        PlayingWidget()
        TonightWidget()
        RemoteControl()
    }
}

struct PlayingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PlayingAttributes.self) { context in
            LockCard(state: context.state)
                .padding(16)
                .environment(\.layoutDirection, .rightToLeft)
                .activityBackgroundTint(.black.opacity(0.55))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    // The whole display may be 160 points tall, no more: every row here is counted.
                    // It reaches into the empty strips above and below its row, so the row itself stays 54 points.
                    PosterView(state: s).frame(width: 48, height: 72)
                        .padding(.top, -4)
                        .padding(.bottom, -14)
                        .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(s.playing ? "מסתיים" : "נותרו").font(.caption2).foregroundStyle(.secondary)
                        Text(s.playing ? clock(s.end) : span(s.left)).font(.title3.bold().monospacedDigit())
                    }
                    .padding(.trailing, 6)
                    .padding(.top, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        // A movie has the place to itself; an episode shares it with its number. Together 52 points
                        // at most: with more, the island passes its limit and the keys below are cut.
                        TitleMark(state: s, height: s.series ? 32 : 48, lines: s.series ? 1 : 2)
                        if s.series, let sub = s.subtitle { Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    .padding(.top, s.series ? 4 : 2)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 5) {
                        Bar(state: s)
                        Keys(state: s)
                    }
                    .padding(.top, 2)
                }
            } compactLeading: {
                PosterView(state: s).frame(width: 17, height: 25).padding(.leading, 3)
            } compactTrailing: {
                HStack(spacing: 3) {
                    if !s.playing { Image(systemName: "pause.fill").font(.system(size: 9, weight: .bold)) }
                    Group {
                        if s.playing && s.showLeft && s.end > Date() {
                            Text(timerInterval: Date()...s.end, countsDown: true)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: s.end.timeIntervalSinceNow >= 3600 ? 54 : 42)
                        } else {
                            Text(s.playing ? clock(s.end) : span(s.left, short: true))
                        }
                    }
                    .font(.system(size: s.showLeft && s.playing ? 13 : 14, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                }
                .foregroundStyle(s.playing ? .white : .white.opacity(0.7))
                .padding(.trailing, 3)
            } minimal: {
                PosterView(state: s).frame(width: 17, height: 25)
            }
            .keylineTint(.white.opacity(0.3))
        }
    }
}

/// 12:50
private func clock(_ d: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "H:mm"
    return f.string(from: d)
}

/// Always in minutes: "1:30" was read as a minute and a half.
private func span(_ seconds: Int, short: Bool = false) -> String {
    let m = max(1, Int((Double(seconds) / 60).rounded()))
    return short ? "\(m)׳" : "\(m) דק׳"
}

private struct PosterView: View {
    let state: PlayingAttributes.ContentState

    private var image: UIImage? {
        if let n = state.posterFile, let u = PlayingAttributes.file(n), let i = UIImage(contentsOfFile: u.path), Self.seen(i) { return i }
        return state.poster.flatMap(UIImage.init(data:)).flatMap { Self.seen($0) ? $0 : nil }
    }
    /// A picture that can't be opened here is not missing, it is all black. Then the small TV is better.
    private static func seen(_ i: UIImage) -> Bool {
        guard let c = i.cgImage else { return false }
        var px = [UInt8](repeating: 0, count: 8 * 8 * 4)
        guard let to = CGContext(data: &px, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return true }
        to.draw(c, in: CGRect(x: 0, y: 0, width: 8, height: 8))
        return stride(from: 0, to: px.count, by: 4).contains { px[$0] > 8 || px[$0 + 1] > 8 || px[$0 + 2] > 8 }
    }

    /// iOS leaves a grey box where a picture has more pixels than its place on the screen,
    /// and the small island has very few: so it is drawn anew for each size.
    private func fitted(_ size: CGSize) -> UIImage? {
        guard let i = image, i.size.width > 0, i.size.height > 0, size.width > 0 else { return nil }
        let f = UIGraphicsImageRendererFormat()
        f.scale = 3
        f.opaque = true
        let k = max(size.width / i.size.width, size.height / i.size.height)
        let w = i.size.width * k, h = i.size.height * k
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in
            i.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
        }
    }

    var body: some View {
        GeometryReader { g in
            ZStack {
                if let image = fitted(g.size) {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Color.white.opacity(0.15)
                    Image(systemName: "tv").font(.system(size: g.size.width * 0.45)).foregroundStyle(.white.opacity(0.8))
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .clipShape(RoundedRectangle(cornerRadius: g.size.width * 0.2, style: .continuous))
        }
    }
}

/// The logo of the title, or its name when there is none.
private struct TitleMark: View {
    let state: PlayingAttributes.ContentState
    let height: CGFloat
    let lines: Int

    private var logo: UIImage? {
        guard let n = state.logoFile, let u = PlayingAttributes.file(n), let d = try? Data(contentsOf: u) else { return nil }
        return UIImage(data: d, scale: 3)
    }

    var body: some View {
        if let logo {
            let k = min(1, height / max(1, logo.size.height))
            Image(uiImage: logo).resizable().aspectRatio(contentMode: .fit)
                .frame(maxWidth: logo.size.width * k, maxHeight: logo.size.height * k)
                .accessibilityLabel(state.title)
        } else {
            Text(state.title).font(.headline).lineLimit(lines).multilineTextAlignment(.center).minimumScaleFactor(0.75)
        }
    }
}

/// Moves by itself while the movie runs; no update is needed for that.
private struct Bar: View {
    let state: PlayingAttributes.ContentState
    var body: some View {
        Group {
            if state.playing && state.end > state.start {
                ProgressView(timerInterval: state.start...state.end, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
            } else {
                ProgressView(value: min(1, max(0, state.progress)))
            }
        }
        .progressViewStyle(.linear)
        .tint(.white)
    }
}

/// Volume on one side, playback on the other, in a single row.
private struct Keys: View {
    let state: PlayingAttributes.ContentState
    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                key(.volDown, "speaker.minus.fill", 16, "הנמכה")
                key(.mute, "speaker.slash.fill", 16, "השתקה")
                key(.volUp, "speaker.plus.fill", 16, "הגברה")
            }
            .foregroundStyle(.white.opacity(0.8))
            .background(Capsule().fill(.white.opacity(0.13)).frame(height: 32))
            Spacer(minLength: 6)
            key(.rewind, "gobackward.10", 20, "10 שניות אחורה")
            key(state.playing ? .pause : .play, state.playing ? "pause.fill" : "play.fill", 25, state.playing ? "השהיה" : "נגינה")
            key(.forward, "goforward.10", 20, "10 שניות קדימה")
            if state.series { key(.nextEpisode, "forward.end.fill", 17, "פרק הבא") }
        }
        .environment(\.layoutDirection, .leftToRight)
    }

    private func key(_ action: TVControlAction, _ symbol: String, _ size: CGFloat, _ name: String) -> some View {
        Button(intent: TVControlIntent(action)) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(minWidth: 34, idealWidth: 46, maxWidth: 46)
                .frame(height: 34)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
    }
}

private struct LockCard: View {
    let state: PlayingAttributes.ContentState
    var body: some View {
        HStack(spacing: 14) {
            PosterView(state: state).frame(width: 58, height: 87)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(state.title).font(.headline).lineLimit(1).minimumScaleFactor(0.75)
                        if let sub = state.subtitle { Text(sub).font(.caption).foregroundStyle(.white.opacity(0.65)).lineLimit(1) }
                    }
                    Spacer(minLength: 6)
                    Text(state.playing ? "מסתיים ב-\(clock(state.end))" : "נותרו \(span(state.left))")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.85))
                }
                Bar(state: state)
                Keys(state: state)
            }
        }
        .foregroundStyle(.white)
    }
}
