import SwiftUI

/// "מתנגן עכשיו" strip with poster – tap the ⓘ for the synopsis of the episode.
struct NowPlayingBar: View {
    let item: NowPlayingItem
    var onChoose: (Int, Int) -> Void = { _, _ in }
    @State private var showDetail = false

    private var subtitle: String? {
        if let sub = item.subtitle { return sub }
        if item.isTV { return "סדרה · לחץ ⓘ לבחירת עונה ופרק" }
        return nil
    }

    var body: some View {
        Button { showDetail = true } label: {
            HStack(spacing: 12) {
                Poster(url: item.posterURL)
                    .frame(width: 40, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("מתנגן עכשיו")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                    Text(item.title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let sub = subtitle {
                        Text(sub)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(1)
                            .contentTransition(.opacity)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "info.circle")
                    .font(.system(size: 18))
                    .foregroundStyle(.white.opacity(0.6))
            }
            .padding(8)
            .padding(.trailing, 6)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.surface))
            .animation(.easeInOut(duration: 0.3), value: item.subtitle)
        }
        .buttonStyle(TileStyle())
        .sheet(isPresented: $showDetail) {
            NowPlayingDetail(item: item, onChoose: onChoose)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }
}

struct NowPlayingDetail: View {
    let item: NowPlayingItem
    var onChoose: (Int, Int) -> Void = { _, _ in }

    @State private var season: Int
    @State private var episode: Int

    init(item: NowPlayingItem, onChoose: @escaping (Int, Int) -> Void = { _, _ in }) {
        self.item = item
        self.onChoose = onChoose
        _season = State(initialValue: item.season ?? 1)
        _episode = State(initialValue: item.episode ?? 1)
    }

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

                    if item.isTV {
                        episodePicker
                    }
                }
                .padding(.horizontal)
            }
            .padding(.bottom, 30)
        }
        .background(Color.black)
        .preferredColorScheme(.dark)
    }

    private var episodePicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("בחירת עונה ופרק")
                .font(.subheadline.bold())
                .foregroundStyle(.white.opacity(0.8))
            Stepper("עונה \(season)", value: $season, in: 1...40)
            Stepper("פרק \(episode)", value: $episode, in: 1...60)
            Button {
                onChoose(season, episode)
            } label: {
                Text("הצג את הפרק הזה")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
                    .background(Capsule().fill(Color.white))
            }
            .buttonStyle(TileStyle())
            .padding(.top, 4)
        }
        .foregroundStyle(.white)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface))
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
