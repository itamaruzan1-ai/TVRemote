import ActivityKit
import AppIntents
import SwiftUI
import UIKit
import WidgetKit

@main
struct TVRemoteWidgets: WidgetBundle {
    var body: some Widget { PlayingLiveActivity() }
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
                    PosterView(state: s).frame(width: 46, height: 69).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(s.playing ? "מסתיים" : "נותרו").font(.caption2).foregroundStyle(.secondary)
                        Text(s.playing ? clock(s.end) : span(s.left)).font(.title3.bold().monospacedDigit())
                    }
                    .padding(.trailing, 4)
                    .padding(.top, 6)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 2) {
                        Text(s.title).font(.headline).lineLimit(1).minimumScaleFactor(0.75)
                        if let sub = s.subtitle { Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    .padding(.top, 6)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 10) {
                        Bar(state: s)
                        Keys(state: s)
                    }
                    .padding(.top, 6)
                }
            } compactLeading: {
                PosterView(state: s).frame(width: 17, height: 25).padding(.leading, 3)
            } compactTrailing: {
                HStack(spacing: 3) {
                    if !s.playing { Image(systemName: "pause.fill").font(.system(size: 9, weight: .bold)) }
                    Text(s.playing ? clock(s.end) : span(s.left, short: true))
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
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

/// 1:08 (hours and minutes) or 48 דק׳
private func span(_ seconds: Int, short: Bool = false) -> String {
    let m = max(1, Int((Double(seconds) / 60).rounded()))
    return m >= 60 ? String(format: "%d:%02d", m / 60, m % 60) : short ? "\(m)׳" : "\(m) דק׳"
}

private struct PosterView: View {
    let state: PlayingAttributes.ContentState

    private var image: UIImage? {
        if let n = state.posterFile, let u = PlayingAttributes.file(n), let i = UIImage(contentsOfFile: u.path) { return i }
        return state.poster.flatMap(UIImage.init(data:))
    }

    var body: some View {
        GeometryReader { g in
            ZStack {
                if let image {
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

private struct Keys: View {
    let state: PlayingAttributes.ContentState
    var body: some View {
        HStack(spacing: 34) {
            key(.rewind, "gobackward.10", 22)
            key(.playPause, state.playing ? "pause.fill" : "play.fill", 28)
            key(.forward, "goforward.10", 22)
        }
        .environment(\.layoutDirection, .leftToRight)
        .frame(maxWidth: .infinity)
    }

    private func key(_ action: TVControlAction, _ symbol: String, _ size: CGFloat) -> some View {
        Button(intent: TVControlIntent(action)) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold)).frame(width: 50, height: 38)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }
}

private struct LockCard: View {
    let state: PlayingAttributes.ContentState
    var body: some View {
        HStack(spacing: 14) {
            PosterView(state: state).frame(width: 62, height: 93)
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
