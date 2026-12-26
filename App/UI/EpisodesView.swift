import SwiftUI

/// Seasons and episodes in the page of a series; a tap plays that episode on the TV.
/// Closed at first: Nuvio itself remembers where you stopped, and the big Play button goes there.
struct EpisodesView: View {
    let show: Int
    let seasons: [Int]
    let busy: Bool
    let scrollTo: (String) -> Void
    let play: (Episode) -> Void

    @State private var open = false
    @State private var season: Int
    @State private var picked = false           // chose a season by hand
    @State private var episodes: [Episode] = []
    @State private var failed = false
    @State private var attempt = 0
    private let last: Episode?

    init(show: Int, seasons: [Int], busy: Bool, scrollTo: @escaping (String) -> Void, play: @escaping (Episode) -> Void) {
        self.show = show
        self.seasons = seasons
        self.busy = busy
        self.scrollTo = scrollTo
        self.play = play
        let last = Episodes.last(show: show)
        self.last = last
        _season = State(initialValue: Self.season(of: last, in: seasons))
    }

    private static func season(of e: Episode?, in seasons: [Int]) -> Int {
        if let s = e?.season, seasons.contains(s) { return s }
        return seasons.first ?? 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if open { list.transition(.opacity) }
        }
        .padding(.top, 4)
    }

    private var header: some View {
        Button {
            Haptics.tick()
            withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { open.toggle() }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "list.and.film").font(.system(size: 17, weight: .semibold))
                VStack(alignment: .leading, spacing: 2) {
                    Text("בחירת פרק ידנית").font(.system(size: 16, weight: .semibold))
                    if let last {
                        Text("האחרון שהשלט ראה: \(last.label)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(open ? 180 : 0))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(height: 58)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white.opacity(0.09)))
            .contentShape(Rectangle())
        }
        .buttonStyle(TileStyle())
        .accessibilityValue(open ? "פתוח" : "סגור")
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 14) {
            if seasons.count > 1 {
                Menu {
                    Picker("עונה", selection: Binding(get: { season }, set: { season = $0; picked = true })) {
                        ForEach(seasons, id: \.self) { Text("עונה \($0)").tag($0) }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Text("עונה \(season)").contentTransition(.numericText())
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 11, weight: .bold))
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(height: 38)
                    .background(Capsule().fill(.white.opacity(0.12)))
                }
            }
            if failed {
                Button("לא הצלחתי לטעון את הפרקים. ניסיון נוסף") { attempt += 1 }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if episodes.isEmpty {
                ProgressView().frame(maxWidth: .infinity).frame(height: 80)
            } else {
                LazyVStack(spacing: 14) { ForEach(episodes) { row($0).id($0.id) } }
            }
        }
        .task(id: "\(season).\(attempt)") {
            failed = false
            episodes = []
            let list = await Episodes.load(show: show, season: season)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                episodes = list ?? []
                failed = list?.isEmpty ?? true
            }
            // Straight to where you are, unless it is in sight anyway.
            if let last, last.season == season, last.number > 2, !picked {
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard !Task.isCancelled else { return }
                scrollTo(last.id)
            }
        }
    }

    private func row(_ e: Episode) -> some View {
        Button { play(e) } label: {
            HStack(spacing: 14) {
                Color(white: 0.16)
                    .frame(width: 124, height: 70)
                    .overlay { if e.still != nil { Poster(url: e.still) } }
                    .overlay {
                        if e.aired {
                            Image(systemName: "play.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(.black.opacity(0.55)))
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        if e.id == last?.id {
                            RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white, lineWidth: 2)
                        }
                    }
                VStack(alignment: .leading, spacing: 4) {
                    Text(e.name.map { "\(e.number). \($0)" } ?? "פרק \(e.number)")
                        .font(.system(size: 16, weight: .semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(detail(e)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(TileStyle())
        .disabled(busy || !e.aired)
        .opacity(e.aired ? 1 : 0.45)
        .accessibilityLabel("הפעלת \(e.label)")
    }

    private func detail(_ e: Episode) -> String {
        guard e.aired else { return e.shortDate.map { "ישודר ב-\($0)" } ?? "עוד לא שודר" }
        return [e.minutes.flatMap { $0 > 0 ? "\($0) דק׳" : nil }, e.shortDate].compactMap { $0 }.joined(separator: " · ")
    }
}
