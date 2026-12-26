import SwiftUI

/// Seasons and episodes in the page of a series; a tap plays that episode on the TV.
struct EpisodesView: View {
    let show: Int
    let seasons: [Int]
    let busy: Bool
    let play: (Episode) -> Void

    @State private var season: Int
    @State private var episodes: [Episode] = []
    @State private var failed = false
    @State private var attempt = 0
    private let last: Episode?

    init(show: Int, seasons: [Int], busy: Bool, play: @escaping (Episode) -> Void) {
        self.show = show
        self.seasons = seasons
        self.busy = busy
        self.play = play
        let last = Episodes.last(show: show)
        self.last = last
        _season = State(initialValue: last.map(\.season).flatMap { seasons.contains($0) ? $0 : nil } ?? seasons.first ?? 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("פרקים").font(.title3.bold())
                Spacer()
                if seasons.count > 1 {
                    Menu {
                        Picker("עונה", selection: $season) {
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
            }
            if failed {
                Button("לא הצלחתי לטעון את הפרקים. ניסיון נוסף") { attempt += 1 }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if episodes.isEmpty {
                ProgressView().frame(maxWidth: .infinity).frame(height: 80)
            } else {
                LazyVStack(spacing: 14) { ForEach(episodes) { row($0) } }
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
