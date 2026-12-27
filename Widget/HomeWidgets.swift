import AppIntents
import SwiftUI
import UIKit
import WidgetKit

struct BoardEntry: TimelineEntry {
    let date: Date
    let board: WidgetBoard
    var page = 0

    /// What plays, as far as is known at this moment. A pause is believed for three hours.
    var now: WidgetBoard.Now? {
        guard let n = board.now else { return nil }
        return (n.playing ? n.end : n.date.addingTimeInterval(3 * 3600)) > date ? n : nil
    }
    var starting: Bool { board.starting.map { date.timeIntervalSince($0) < 90 } ?? false }
}

struct BoardProvider: TimelineProvider {
    func placeholder(in context: Context) -> BoardEntry { BoardEntry(date: Date(), board: WidgetBoard()) }

    func getSnapshot(in context: Context, completion: @escaping (BoardEntry) -> Void) {
        completion(BoardEntry(date: Date(), board: .load(), page: WidgetBoard.page))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BoardEntry>) -> Void) {
        let board = WidgetBoard.load(), page = WidgetBoard.page, start = Date()
        // Other suggestions every five hours, and a look again when the movie should have ended.
        var times = [start, start.addingTimeInterval(5 * 3600), start.addingTimeInterval(10 * 3600)]
        if let n = board.now { times.append(n.playing ? n.end.addingTimeInterval(1) : n.date.addingTimeInterval(3 * 3600 + 1)) }
        if let s = board.starting { times.append(s.addingTimeInterval(91)) }
        let entries = times.filter { $0 >= start }.sorted().map { t in
            BoardEntry(date: t, board: board, page: page + Int(t.timeIntervalSince(start) / (5 * 3600)))
        }
        completion(Timeline(entries: entries, policy: .after(start.addingTimeInterval(15 * 3600))))
    }
}

private func picture(_ name: String?) -> UIImage? {
    name.flatMap { PlayingAttributes.file($0) }.flatMap { UIImage(contentsOfFile: $0.path) }
}

private func time(_ d: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "H:mm"
    return f.string(from: d)
}

private struct Cover: View {
    let file: String?
    var title = ""
    var corner: CGFloat = 12
    var body: some View {
        Color.white.opacity(0.1)
            .overlay {
                if let i = picture(file) {
                    Image(uiImage: i).resizable().widgetAccentedRenderingMode(.fullColor).aspectRatio(contentMode: .fill)
                } else {
                    Text(title).font(.caption2.weight(.semibold)).multilineTextAlignment(.center).padding(4)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

/// The Hebrew logo of a title, or its name.
private struct Mark: View {
    let file: String?
    let title: String
    var font: Font = .headline
    var lines = 1
    var height: CGFloat = 30
    var body: some View {
        if let n = file, let u = PlayingAttributes.file(n), let d = try? Data(contentsOf: u), let i = UIImage(data: d, scale: 3) {
            let k = min(1, height / max(1, i.size.height))
            Image(uiImage: i).resizable().widgetAccentedRenderingMode(.fullColor).aspectRatio(contentMode: .fit)
                .frame(maxWidth: i.size.width * k, maxHeight: i.size.height * k)
                .accessibilityLabel(title)
        } else {
            Text(title).font(font).lineLimit(lines).minimumScaleFactor(0.75)
        }
    }
}

/// The poster itself, large and soft, behind everything.
private struct Backdrop: View {
    let file: String?
    var body: some View {
        ZStack {
            Color(white: 0.09)
            if let i = picture(file) {
                Image(uiImage: i).resizable().aspectRatio(contentMode: .fill).blur(radius: 24, opaque: true).opacity(0.45)
            }
        }
    }
}

// MARK: - what plays, or where to go on

struct PlayingWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetBoard.playing, provider: BoardProvider()) { e in
            PlayingBoard(entry: e)
                .environment(\.layoutDirection, .rightToLeft)
                .foregroundStyle(.white)
                .containerBackground(for: .widget) { Backdrop(file: e.now != nil ? e.now?.file : e.board.next?.title.file) }
        }
        .configurationDisplayName("מתנגן וממשיכים")
        .description("בזמן צפייה: שעת סיום וכפתורים. אחר כך: הפרק הבא בלחיצה אחת.")
        .supportedFamilies([.systemMedium, .systemSmall])
    }
}

private struct PlayingBoard: View {
    @Environment(\.widgetFamily) private var family
    let entry: BoardEntry

    var body: some View {
        if let n = entry.now {
            if family == .systemSmall { smallNow(n) } else { wideNow(n) }
        } else if let n = entry.board.next {
            if family == .systemSmall { smallNext(n) } else { wideNext(n) }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "play.tv").font(.title2)
                Text("מה שתראה בטלוויזיה יופיע כאן").font(.caption).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.7))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func status(_ n: WidgetBoard.Now) -> String {
        n.playing ? "מסתיים ב-\(time(n.end))" : "בהשהיה · נותרו \(max(1, n.left / 60)) דק׳"
    }

    @ViewBuilder private func bar(_ n: WidgetBoard.Now) -> some View {
        Group {
            if n.playing {
                ProgressView(timerInterval: n.start...n.end, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
            } else {
                ProgressView(value: min(1, max(0, n.progress)))
            }
        }
        .progressViewStyle(.linear)
        .tint(.white)
    }

    private func key(_ a: TVControlAction, _ symbol: String, _ size: CGFloat, _ name: String) -> some View {
        Button(intent: TVControlIntent(a)) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 36).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
    }

    private func wideNow(_ n: WidgetBoard.Now) -> some View {
        HStack(spacing: 14) {
            Cover(file: n.file, title: n.title).aspectRatio(2 / 3, contentMode: .fit)
            VStack(alignment: .leading, spacing: 0) {
                Mark(file: n.logo, title: n.title)
                if let s = n.subtitle { Text(s).font(.caption).foregroundStyle(.white.opacity(0.7)).lineLimit(1) }
                Text(status(n)).font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.white.opacity(0.9)).padding(.top, 3)
                Spacer(minLength: 4)
                bar(n)
                HStack(spacing: 0) {
                    key(.rewind, "gobackward.10", 19, "10 שניות אחורה")
                    key(n.playing ? .pause : .play, n.playing ? "pause.fill" : "play.fill", 25, n.playing ? "השהיה" : "נגינה")
                    key(.forward, "goforward.10", 19, "10 שניות קדימה")
                    if n.series { key(.nextEpisode, "forward.end.fill", 17, "פרק הבא") }
                }
                .environment(\.layoutDirection, .leftToRight)
                .padding(.top, 6)
            }
        }
    }

    private func smallNow(_ n: WidgetBoard.Now) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Cover(file: n.file, title: "", corner: 8).frame(width: 44, height: 66)
                Spacer()
                Button(intent: TVControlIntent(n.playing ? .pause : .play)) {
                    Image(systemName: n.playing ? "pause.fill" : "play.fill").font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.black).frame(width: 44, height: 44).background(Circle().fill(.white))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(n.playing ? "השהיה" : "נגינה")
            }
            Spacer(minLength: 4)
            Mark(file: n.logo, title: n.title, font: .subheadline.bold(), height: 26)
            Text(n.playing ? "מסתיים ב-\(time(n.end))" : "נותרו \(max(1, n.left / 60)) דק׳")
                .font(.caption.monospacedDigit()).foregroundStyle(.white.opacity(0.75))
            bar(n).padding(.top, 6)
        }
    }

    private func detail(_ n: WidgetBoard.Next) -> String {
        guard let s = n.season, let e = n.episode else { return "להמשיך מאיפה שעצרת" }
        return "עונה \(s) · פרק \(e)"
    }

    private func wideNext(_ n: WidgetBoard.Next) -> some View {
        HStack(spacing: 14) {
            Link(destination: page(n.title)) { Cover(file: n.title.file, title: n.title.title).aspectRatio(2 / 3, contentMode: .fit) }
            VStack(alignment: .leading, spacing: 3) {
                Text(n.progress > 0 ? "ממשיכים" : "הפרק הבא").font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.65))
                Mark(file: n.title.logo, title: n.title.title, font: .title3.bold(), lines: 2, height: 40)
                Text(detail(n)).font(.subheadline).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                Spacer(minLength: 4)
                Button(intent: PlayNextIntent()) {
                    Label(entry.starting ? "מפעיל…" : "הפעלה בטלוויזיה", systemImage: entry.starting ? "tv" : "play.fill")
                        .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: 38)
                        .background(Capsule().fill(.white.opacity(entry.starting ? 0.6 : 1)))
                }
                .buttonStyle(.plain)
                .disabled(entry.starting)
            }
        }
    }

    private func smallNext(_ n: WidgetBoard.Next) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Cover(file: n.title.file, title: "", corner: 8).frame(width: 44, height: 66)
                Spacer()
                Button(intent: PlayNextIntent()) {
                    Image(systemName: entry.starting ? "ellipsis" : "play.fill").font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.black).frame(width: 44, height: 44).background(Circle().fill(.white))
                }
                .buttonStyle(.plain)
                .disabled(entry.starting)
                .accessibilityLabel("הפעלה בטלוויזיה")
            }
            Spacer(minLength: 4)
            Mark(file: n.title.logo, title: n.title.title, font: .subheadline.bold(), lines: 2, height: 30)
            Text(entry.starting ? "מפעיל…" : detail(n)).font(.caption).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
        }
    }
}

private func page(_ t: WidgetBoard.Title) -> URL { URL(string: "gabrielshalat://title/\(t.type)/\(t.tmdb)")! }

// MARK: - tonight

struct TonightWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetBoard.tonight, provider: BoardProvider()) { e in
            TonightBoard(entry: e)
                .environment(\.layoutDirection, .rightToLeft)
                .foregroundStyle(.white)
                .containerBackground(for: .widget) { Color(white: 0.09) }
        }
        .configurationDisplayName("מה רואים הערב")
        .description("הסרטים והסדרות המובילים היום, וחיפוש סרט בלחיצה.")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

private struct TonightBoard: View {
    let entry: BoardEntry

    private var three: [WidgetBoard.Title] {
        let p = entry.board.picks
        guard p.count >= 3 else { return p }
        let pages = p.count / 3, n = ((entry.page % pages) + pages) % pages
        return Array(p[n * 3..<n * 3 + 3])
    }

    var body: some View {
        HStack(spacing: 10) {
            if three.isEmpty {
                Text("פתח את השלט פעם אחת וההמלצות יופיעו כאן")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center).frame(maxWidth: .infinity)
            }
            ForEach(three) { t in
                Link(destination: page(t)) { Cover(file: t.file, title: t.title, corner: 14).frame(maxWidth: .infinity, maxHeight: .infinity) }
                    .accessibilityLabel(t.title)
            }
            VStack(spacing: 10) {
                Link(destination: URL(string: "gabrielshalat://search")!) { side("magnifyingglass", strong: true) }
                    .accessibilityLabel("חיפוש סרט")
                Button(intent: TurnPicksIntent()) { side("arrow.clockwise", strong: false) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("הצעות אחרות")
            }
            .frame(width: 50)
        }
        .padding(12)
    }

    private func side(_ symbol: String, strong: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(strong ? .black : .white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(strong ? Color.white : Color.white.opacity(0.15)))
    }
}
