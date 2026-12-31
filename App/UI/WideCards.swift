import SwiftUI

/// "מקום 1 ב-Apple TV · פרק חדש ביום רביעי", above the name of a title.
struct NewsLine: View {
    let match: MediaMatch
    @ObservedObject private var novelty = Novelty.shared

    var body: some View {
        ZStack {
            if let line = novelty.news[match.id]?.line {
                Text(line).font(.footnote.weight(.semibold)).foregroundStyle(.white.opacity(0.8)).lineLimit(1).minimumScaleFactor(0.8)
                    .transition(.opacity)
            }
        }
        .task(id: match.id) { await novelty.ask(match) }
    }
}

/// Empties a shelf, after one question.
struct ClearKey: View {
    let title: String
    let clear: () -> Void
    @State private var sure = false

    var body: some View {
        Button { Haptics.tick(); sure = true } label: {
            Text("נקה הכול").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.55)).frame(minHeight: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .confirmationDialog("לנקות את \"\(title)\"?", isPresented: $sure, titleVisibility: .visible) {
            Button("נקה הכול", role: .destructive) { withAnimation { clear() } }
            Button("ביטול", role: .cancel) {}
        }
    }
}

/// A shelf of wide pictures. The large ones carry the title's logo, the small ones have the name under them.
struct WideRow: View {
    struct Item: Identifiable {
        var id: String { match.id }
        let match: MediaMatch
        let line: String
        var progress: Double?
    }

    let id: String
    let title: String
    let items: [Item]
    var big = false
    var drop: ((MediaMatch?) -> Void)?          // one title off the shelf, or all of them
    let open: (MediaMatch, String) -> Void
    let play: (MediaMatch) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title).font(.title3.bold())
                if let drop {
                    Spacer(minLength: 8)
                    ClearKey(title: title) { drop(nil) }
                }
            }
            .padding(.horizontal, 20)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(items) { i in
                        WideCard(item: i, big: big, spot: id + i.id, drop: drop.map { d in { d(i.match) } }, open: { open(i.match, id + i.id) }, play: { play(i.match) })
                            .scrollTransition(axis: .horizontal) { v, phase in
                                v.scaleEffect(phase.isIdentity ? 1 : 0.94).opacity(phase.isIdentity ? 1 : 0.6)
                            }
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .frame(height: big ? Pad.size(169) + 5 : Pad.size(117) + 47)
        }
    }
}

private struct WideCard: View {
    let item: WideRow.Item
    let big: Bool
    let spot: String
    var drop: (() -> Void)?
    let open: () -> Void
    let play: () -> Void
    @ObservedObject private var novelty = Novelty.shared
    @ObservedObject private var taste = Taste.shared
    @State private var logo: UIImage?

    private var size: CGSize { big ? CGSize(width: Pad.size(300), height: Pad.size(169)) : CGSize(width: Pad.size(208), height: Pad.size(117)) }

    var body: some View {
        let m = item.match, saved = taste.vote(for: m) == .want, wide = novelty.news[m.id]?.backdrop
        Button(action: open) {
            VStack(alignment: .leading, spacing: 7) {
                Color(white: 0.13)
                    .frame(width: size.width, height: size.height)
                    // Its own colors until the wide picture is here.
                    .overlay { Poster(url: wide ?? m.poster, points: wide == nil ? 0 : size.width).blur(radius: wide == nil ? 18 : 0, opaque: true) }
                    .overlay(alignment: .bottom) {
                        if big {
                            LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom).frame(height: 108)
                        }
                    }
                    .overlay(alignment: .bottomLeading) { if big { words.padding(14) } }
                    .overlay(alignment: .bottom) {
                        if let p = item.progress {
                            Capsule().fill(.white.opacity(0.35)).frame(height: 4)
                                .overlay(alignment: .leading) { Capsule().fill(.white).frame(width: (size.width - 20) * p) }
                                .padding(10)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .spot(spot)
                if !big {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(m.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
                        Text(item.line).font(.caption).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                    }
                    .frame(width: size.width, alignment: .leading)
                }
            }
        }
        .buttonStyle(TileStyle())
        .contextMenu {
            Button(action: play) { Label("הפעלה בטלוויזיה", systemImage: "play.fill") }
            Button { withAnimation { taste.set(saved ? nil : .want, for: m) } } label: {
                Label(saved ? "הסרה מהרשימה" : "שמירה לרשימה", systemImage: "bookmark")
            }
            Button(action: open) { Label("תקציר וטריילר", systemImage: "info.circle") }
            LessKey(match: m)
            if let drop { Button(role: .destructive) { withAnimation { drop() } } label: { Label("הסרה מכאן", systemImage: "trash") } }
        }
        .accessibilityLabel(m.title)
        .task(id: m.id) {
            await novelty.ask(m)
            guard big, !Task.isCancelled else { return }
            let i = await TitleLogo.image(for: m)
            withAnimation(.easeOut(duration: 0.25)) { logo = i }
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let logo {
                Image(uiImage: logo).resizable().aspectRatio(contentMode: .fit).frame(maxWidth: Pad.size(150), maxHeight: Pad.size(50), alignment: .bottomLeading)
            } else {
                Text(item.match.title).font(.title3.bold()).foregroundStyle(.white).lineLimit(2)
            }
            Text(item.line).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.8)).lineLimit(1)
        }
    }
}

/// The categories, each with a picture out of it.
struct GenreCards: View {
    let kind: WatchKind
    let filters: [WatchFilter]
    let arrange: () -> Void
    let choose: (WatchFilter) -> Void
    @State private var covers: [String: URL] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("לפי ז׳אנר").font(.title3.bold())
                Spacer()
                Button(action: arrange) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 44, height: 34)
                        .background(Capsule().fill(Color.white.opacity(0.1)))
                }
                .buttonStyle(TileStyle())
                .accessibilityLabel("סידור הקטגוריות והמדפים")
            }
            .padding(.horizontal, 20)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) {
                    ForEach(filters) { f in card(f) }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .frame(height: Pad.size(150))
        }
        .task {
            let c = await Taste.shared.covers(kind)
            withAnimation(.easeOut(duration: 0.3)) { covers = c }
            // The order of the Israeli page takes a little longer.
            if let u = await Taste.shared.israeliCover(kind) { withAnimation(.easeOut(duration: 0.3)) { covers[WatchFilter.israeli.rawValue] = u } }
        }
    }

    private func card(_ f: WatchFilter) -> some View {
        let color = Color(hue: (Double(WatchFilter.allCases.firstIndex(of: f) ?? 0) * 0.382 + 0.7).truncatingRemainder(dividingBy: 1), saturation: 0.62, brightness: 0.36)
        return Button {
            Haptics.tick()
            choose(f)
        } label: {
            color
                .frame(width: Pad.size(118), height: Pad.size(150))
                .overlay { if let u = covers[f.rawValue] { Poster(url: u) } }
                .overlay(LinearGradient(colors: [color.opacity(0.2), color.opacity(0.95)], startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .bottomLeading) {
                    Text(f.title).font(.system(size: 17, weight: .bold)).foregroundStyle(.white).padding(12)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(TileStyle())
    }
}
