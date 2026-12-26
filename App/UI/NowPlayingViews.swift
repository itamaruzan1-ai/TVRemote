import SwiftUI

/// Where the small poster sits on the screen: the launch show lands on it.
@MainActor
enum LandingSpot { static var frame: CGRect? }

/// "מתנגן עכשיו" strip with poster. The ⓘ (and the tap) exist only when there is a synopsis.
struct NowPlayingBar: View {
    let item: NowPlayingItem
    @State private var showDetail = false

    var body: some View {
        Button { showDetail = true } label: {
            HStack(spacing: 12) {
                Poster(url: item.posterURL)
                    .frame(width: 40, height: 60)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { LandingSpot.frame = $0 }
                    .onDisappear { LandingSpot.frame = nil }
                VStack(alignment: .leading, spacing: 2) {
                    Text("מתנגן עכשיו")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.5))
                    Text(item.title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    if let sub = item.subtitle {
                        Text(sub)
                            .font(.system(size: 12))
                            .foregroundStyle(.white.opacity(0.6))
                            .lineLimit(1)
                            .contentTransition(.opacity)
                    }
                }
                Spacer(minLength: 0)
                if item.hasInfo {
                    Image(systemName: "info.circle")
                        .font(.system(size: 18))
                        .foregroundStyle(.white.opacity(0.6))
                        .transition(.opacity)
                }
            }
            .padding(8)
            .padding(.trailing, 6)
            .glassKey(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .animation(.easeInOut(duration: 0.3), value: item)
        }
        .buttonStyle(TileStyle())
        .allowsHitTesting(item.hasInfo)
        .sheet(isPresented: $showDetail) {
            NowPlayingDetail(item: item)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }
}

struct NowPlayingDetail: View {
    let item: NowPlayingItem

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
                    if item.autoTranslated {
                        Text("תורגם אוטומטית מאנגלית").font(.caption).foregroundStyle(.white.opacity(0.45))
                    }
                }
                .padding(.horizontal)
            }
            .padding(.bottom, 30)
        }
        .background(Color.black)
        .preferredColorScheme(.dark)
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
