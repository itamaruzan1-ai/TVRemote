import SwiftUI

/// Seasons and episodes in the page of a series; a tap plays that episode on the TV.
/// Shown only when asked for (the button next to Play): Nuvio itself remembers where you stopped.
struct EpisodesView: View {
    let show: Int
    let seasons: [Int]
    let busy: Bool
    let scrollTo: (String) -> Void
    let play: (Episode) -> Void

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
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("פרקים").font(.title3.bold())
                    if let last {
                        Text("האחרון שהשלט ראה: \(last.label)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 8)
                if seasons.count > 1 { seasonMenu }
            }
            if failed {
                Button("לא הצלחתי לטעון את הפרקים. ניסיון נוסף") { attempt += 1 }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if episodes.isEmpty {
                ForEach(0..<4, id: \.self) { _ in
                    HStack(spacing: 14) {
                        Shimmer(corner: 12).frame(width: Pad.size(124), height: Pad.size(70))
                        VStack(alignment: .leading, spacing: 9) {
                            Shimmer().frame(width: 130, height: 14)
                            Shimmer().frame(width: 80, height: 10)
                        }
                    }
                }
            } else {
                LazyVStack(spacing: 14) { ForEach(episodes) { row($0).id($0.id) } }
            }
        }
        .padding(.top, 8)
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
                try? await Task.sleep(nanoseconds: 500_000_000)
                if !Task.isCancelled { scrollTo(last.id) }
            }
            // Meanwhile the names that have no Hebrew get one. Another season stops it.
            await Episodes.hebrew(show: show, season: season) { l in
                if !Task.isCancelled { withAnimation(.easeOut(duration: 0.25)) { episodes = l } }
            }
        }
    }

    private var seasonMenu: some View {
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

    private func row(_ e: Episode) -> some View {
        Button { play(e) } label: {
            HStack(spacing: 14) {
                Color(white: 0.16)
                    .frame(width: Pad.size(124), height: Pad.size(70))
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
