import SwiftUI
import UniformTypeIdentifiers

/// Search a movie/series. Everything sits next to the thumb: the search box at the bottom,
/// above it the latest titles, or the results – best match closest. Pull down to close.
struct MovieSearchView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [MediaMatch] = []
    @State private var loading = false
    @State private var searched = false
    @State private var path: [MediaMatch] = []
    @StateObject private var flow = PlayFlow()
    @ObservedObject private var recent = RecentTitles.shared
    @ObservedObject private var favorites = Favorites.shared
    @State private var pastFavorites = false
    @State private var arranging = false
    @State private var dragged: String?
    @FocusState private var focused: Bool

    private let rowHeight: CGFloat = 104
    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var showsRecent: Bool { trimmed.isEmpty }

    /// Only as tall as what it shows.
    private var sheetHeight: CGFloat {
        guard path.isEmpty else { return 660 }
        // With the keyboard up iOS adds about 20 points of its own; without this they show as a gap on top.
        let bar: CGFloat = 76, top: CGFloat = focused ? 6 : 26
        let list = showsRecent ? (rail.isEmpty ? 80 : 243) : results.isEmpty ? 110 : min(CGFloat(results.count), 5) * rowHeight
        // The question "play this?" is taller than a short list.
        return max(top + list + bar, flow.asking == nil ? 0 : 350)
    }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                Color.clear.frame(minHeight: 14, maxHeight: 26)
                Spacer(minLength: 0)
                if showsRecent {
                    if rail.isEmpty { hint("סרטים שתפעיל יופיעו כאן") } else { recentRail }
                } else if results.isEmpty {
                    hint(searched && !loading ? "לא מצאתי \"\(trimmed)\"" : "מחפש…")
                } else {
                    resultList
                }
                searchBar
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: MediaMatch.self) { m in
                TitlePage(match: m, busy: flow.showing != nil, pulledDown: { if !path.isEmpty { path.removeLast() } }, another: { n, _ in path.append(n) }) { flow.ask(m, episode: $0, always: $0 != nil) }
            }
            .task(id: trimmed) { await live() }
        }
        .playFlow(flow) { dismiss() }
        #if DEBUG
        .task { await demoLaunch() }
        #endif
        .sheet(isPresented: $arranging) { ArrangeFavorites() }
        .presentationDetents([.height(sheetHeight)])
        .interactiveDismissDisabled(!path.isEmpty)      // from a title, a pull goes back to the search
        .presentationDragIndicator(.visible)
        .presentationContentInteraction(.scrolls)
        .animation(.spring(response: 0.38, dampingFraction: 0.85), value: sheetHeight)
        .preferredColorScheme(.dark)
    }

    private func hint(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).padding(28)
    }

    private func open(_ m: MediaMatch) {
        focused = false
        path.append(m)
    }

    // MARK: favorites and recent, in one rail

    private struct RailItem: Identifiable {
        let id: String
        let match: MediaMatch
        let favorite: Bool
    }

    /// Favorites first; keep swiping and the latest titles follow.
    private var rail: [RailItem] {
        favorites.items.map { RailItem(id: "f" + $0.id, match: $0, favorite: true) }
            + recent.items.filter { !favorites.contains($0) }.map { RailItem(id: "r" + $0.id, match: $0, favorite: false) }
    }

    private var onFavorites: Bool { !favorites.items.isEmpty && !pastFavorites }

    private var recentRail: some View {
        let items = rail
        let firstRecent = items.first { !$0.favorite }?.id
        let recents = items.filter { !$0.favorite }.count
        let favoritesWidth: CGFloat = recents == items.count ? 0 : CGFloat(items.count - recents) * 144 + 20
        return ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 16) {
                    if !favorites.items.isEmpty { heading("מועדפים", on: onFavorites, items.first?.id, proxy) }
                    if firstRecent != nil { heading("אחרונים", on: !onFavorites, firstRecent, proxy, past: true) }
                    Spacer()
                    Button(onFavorites ? "סידור" : "ניקוי") {
                        if onFavorites {
                            focused = false
                            arranging = true
                        } else {
                            withAnimation { recent.clear() }
                            pastFavorites = false
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
                }
                .animation(.easeOut(duration: 0.2), value: onFavorites)
                .padding(.horizontal, 22)
                ScrollView(.horizontal) {
                    // Laid out from the left with the order reversed: scrolling to a place in a
                    // right-to-left row is unreliable. Every poster takes 132 and a gap of 12.
                    HStack(spacing: 12) {
                        ForEach(items.reversed()) { i in
                            let leads = i.id == items.first?.id || i.id == firstRecent
                            movable(i)
                                .environment(\.layoutDirection, .rightToLeft)
                                .padding(.trailing, leads ? 20 : 0)
                                .overlay(alignment: .trailing) {
                                    if i.id == firstRecent && favoritesWidth > 0 {
                                        Capsule().fill(.white.opacity(0.2)).frame(width: 2, height: 110).offset(x: -3)
                                    }
                                }
                                .transition(.scale(scale: 0.6).combined(with: .opacity))
                        }
                    }
                    // Even a single recent title can reach the edge, under its heading.
                    .padding(.leading, favoritesWidth > 0 && recents > 0
                             ? max(20, UIScreen.main.bounds.width - CGFloat(recents) * 144 - 8) : 20)
                }
                .defaultScrollAnchor(.trailing)
                .onScrollGeometryChange(for: Bool.self) { g in
                    let passed = g.contentSize.width - g.contentOffset.x - g.containerSize.width
                    return favoritesWidth > 0 && passed > favoritesWidth - 70
                } action: { _, past in
                    pastFavorites = past
                }
                .scrollIndicators(.hidden)
                .scrollClipDisabled()           // a held poster grows and must not be cut
                .frame(height: 198)
                .environment(\.layoutDirection, .leftToRight)
            }
        }
        .padding(.bottom, 8)
    }

    private func heading(_ title: String, on: Bool, _ target: String?, _ proxy: ScrollViewProxy, past: Bool = false) -> some View {
        Button {
            guard let target else { return }
            Haptics.tick()
            pastFavorites = past && !favorites.items.isEmpty
            withAnimation(.easeInOut(duration: 0.35)) { proxy.scrollTo(target, anchor: .trailing) }
        } label: {
            Text(title).font(.title3.bold()).foregroundStyle(on ? .white : .white.opacity(0.35))
        }
        .buttonStyle(.plain)
    }

    /// Hold a favorite and keep dragging: the others make room, like on the Home Screen.
    @ViewBuilder
    private func movable(_ i: RailItem) -> some View {
        if i.favorite {
            tile(i)
                .onDrag {
                    dragged = i.match.id
                    return NSItemProvider(object: i.match.id as NSString)
                }
                .onDrop(of: [.text], delegate: FavoriteDrop(target: i.match.id, dragged: $dragged))
        } else {
            tile(i)
        }
    }

    /// The poster itself is the button: it asks, then plays.
    private func tile(_ i: RailItem) -> some View {
        let m = i.match
        return Button {
            focused = false
            flow.ask(m, always: true)
        } label: {
            Color(white: 0.16)
                .frame(width: 132, height: 198)
                .overlay { Poster(url: m.poster, points: 132) }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.1)))
        }
        .buttonStyle(TileStyle())
        .contentShape([.contextMenuPreview, .dragPreview], RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contextMenu {
            Button { withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { favorites.toggle(m) } } label: {
                Label(i.favorite ? "הסרה מהמועדפים" : "הוספה למועדפים", systemImage: i.favorite ? "star.slash" : "star")
            }
            if i.favorite && favorites.items.count > 1 {
                Button {
                    focused = false
                    arranging = true
                } label: { Label("שינוי הסדר", systemImage: "arrow.left.arrow.right") }
            }
            Button { open(m) } label: { Label("תקציר וטריילר", systemImage: "info.circle") }
            if !i.favorite {
                Button(role: .destructive) {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                        if let n = recent.items.firstIndex(where: { $0.id == m.id }) { recent.remove(at: IndexSet(integer: n)) }
                    }
                } label: { Label("מחיקה", systemImage: "trash") }
            }
        }
        .accessibilityLabel("הפעלת \(m.title)")
    }

    private func playButton(_ m: MediaMatch, size: CGFloat) -> some View {
        Button {
            focused = false
            flow.ask(m)
        } label: {
            Image(systemName: "play.fill")
                .font(.system(size: size * 0.4, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Circle().fill(.white.opacity(0.12)))
        }
        .buttonStyle(TileStyle())
        .accessibilityLabel("הפעלת \(m.title)")
    }

    // MARK: results

    private var resultList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(results.reversed()) { m in
                    HStack(spacing: 12) {
                        Button { open(m) } label: { resultLabel(m) }.buttonStyle(TileStyle())
                        playButton(m, size: 44)
                    }
                    .padding(.horizontal, 20)
                    .frame(height: rowHeight)
                }
            }
        }
        .defaultScrollAnchor(.bottom)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .sharpScrollEdges()
        .clipped()
        .frame(maxHeight: CGFloat(results.count) * rowHeight)
        .id(trimmed.isEmpty ? "" : results.first?.id)      // new results start from the best match again
    }

    private func resultLabel(_ m: MediaMatch) -> some View {
        HStack(spacing: 14) {
            Poster(url: m.poster, points: 60)
                .frame(width: 60, height: 90)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(m.title).font(.headline).lineLimit(1)
                Text([m.year, m.type == "series" ? "סדרה" : "סרט"].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                if let o = m.overview, !o.isEmpty {
                    Text(o).font(.caption).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private var searchBar: some View {
        BottomSearchField(prompt: "שם הסרט או הסדרה", text: $query, focused: $focused, loading: loading) {
            focused = false
            Task { await full() }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    /// Runs on every letter; a newer letter cancels it.
    private func live() async {
        guard trimmed.count >= 2 else {
            results = []
            searched = false
            loading = false
            return
        }
        searched = false
        loading = true
        try? await Task.sleep(nanoseconds: 180_000_000)
        guard !Task.isCancelled else { return }
        let found = await MediaLauncher.liveSearch(trimmed)
        guard !Task.isCancelled else { return }
        if let found, !found.isEmpty {
            results = found
            loading = false
            searched = true
            return
        }
        // Nothing yet: if the typing stopped, try the wider search (similar names, English catalog).
        try? await Task.sleep(nanoseconds: 450_000_000)
        guard !Task.isCancelled else { return }
        await full()
    }

    private func full() async {
        let q = trimmed
        guard !q.isEmpty else { return }
        loading = true
        let found = await MediaLauncher.search(q)
        guard q == trimmed, !Task.isCancelled else { return }
        results = found
        loading = false
        searched = true
    }

}

extension View {
    /// iOS 26 blurs list content near bars; here that covered the results.
    @ViewBuilder
    func sharpScrollEdges() -> some View {
        if #available(iOS 26.0, *) { self.scrollEdgeEffectHidden(true, for: .all) } else { self }
    }
}

/// A movie or series before playing it: picture, details and synopsis.
struct TitlePage: View {
    let match: MediaMatch
    let busy: Bool
    var posterSpot: String? = nil           // where a flying poster lands
    var posterVisible = true
    var pulling: (CGFloat) -> Void = { _ in }
    var pulledDown: () -> Void = {}          // back to where it was opened from
    var another: ((MediaMatch, String) -> Void)?        // one of "more like this", and the place its poster is in
    var person: ((PersonPage.Visit) -> Void)?           // one of the actors
    let play: (Episode?) -> Void

    private struct Star: Identifiable { let id: Int; let name: String; let face: URL; var part: String? }       // and whom they play
    @State private var cast: [Star] = []
    @State private var alike: [MediaMatch] = []
    @State private var known = false            // the details came
    @State private var seasons: [Int] = []
    @State private var atTop = true
    @State private var choosing = false         // the list of episodes is open
    @State private var overview: String?
    @State private var backdrop: URL?
    @State private var noBackdrop = false       // nowhere to be found: the poster itself is the picture
    @State private var facts: [String] = []
    @State private var rating: Double = 0
    @State private var genres = ""
    @State private var loaded = false
    @State private var logo: TitleLogo.Art?
    @State private var trailer: Trailer?
    @State private var showTrailer = false
    @ObservedObject private var taste = Taste.shared
    @ObservedObject private var favorites = Favorites.shared

    var body: some View {
        VStack(spacing: 0) {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                hero
                VStack(alignment: .leading, spacing: 14) {
                NewsLine(match: match).padding(.bottom, -10)
                Text(match.title)
                    .font(.title.bold())
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, -8)           // the facts belong to it
                HStack(spacing: 8) {
                    if rating > 0 {
                        Label(String(format: "%.1f", rating), systemImage: "star.fill").foregroundStyle(.yellow)
                    }
                    Text(([match.year, facts.isEmpty ? (match.type == "series" ? "סדרה" : "סרט") : nil].compactMap { $0 } + facts).joined(separator: " · "))
                        .foregroundStyle(.white.opacity(0.75))
                }
                .font(.subheadline)
                if !genres.isEmpty { Text(genres).font(.subheadline).foregroundStyle(.white.opacity(0.75)) }
                actions
                if let overview {
                    MoreText(text: overview)
                } else if loaded {
                    Text("אין תקציר זמין.").foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(0..<3, id: \.self) { i in Shimmer().frame(height: 14).padding(.trailing, i == 2 ? 120 : 0) }
                    }
                }
                if choosing, seasons.isEmpty {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 24).id("episodes")
                } else if choosing, let id = match.tmdb {
                    EpisodesView(show: id, seasons: seasons, busy: busy, scrollTo: { target in
                        withAnimation(.easeInOut(duration: 0.4)) { proxy.scrollTo(target, anchor: .center) }
                    }) { e in
                        Haptics.click()
                        play(e)
                    }
                    .id("episodes")
                    .transition(.opacity)
                }
                }
                .frame(maxWidth: Pad.on ? 860 : .infinity, alignment: .leading)     // long lines are hard to read
                .padding(.horizontal, 20)
                if !choosing {
                    if cast.count > 2 { faces.padding(.top, 14).transition(.opacity) }
                    if alike.count > 2, another != nil { more.padding(.top, 14).transition(.opacity) }
                }
            }
            .padding(.bottom, 36)
            .containerRelativeFrame(.horizontal, alignment: .leading)       // as wide as the screen, whatever is in it
        }
        .ignoresSafeArea(.container, edges: .top)
        .onChange(of: choosing) { _, on in
            guard on else { return }
            Task {
                try? await Task.sleep(nanoseconds: 80_000_000)
                withAnimation(.easeInOut(duration: 0.4)) { proxy.scrollTo("episodes", anchor: UnitPoint(x: 0.5, y: 0.12)) }
            }
        }
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top <= 2 } action: { _, top in atTop = top }
        }
        .sharpScrollEdges()
        .mask {         // the text ends softly above the buttons, never behind them
            VStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 30)
            }
            .ignoresSafeArea(edges: .top)
        }
            HStack(spacing: 10) {
                PlayKey(match: match, play: { play(nil) }) {
                    HStack(spacing: 10) {
                        if busy { ProgressView().tint(.black) } else { Image(systemName: "play.fill") }
                        Text(busy ? "מפעיל…" : "הפעלה בטלוויזיה").lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(Capsule().fill(.white))
                }
                .disabled(busy)
                if hasEpisodes && Store.shared.useADB {
                    Button {
                        Haptics.tick()
                        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { choosing.toggle() }
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: choosing ? "xmark" : "list.and.film").contentTransition(.symbolEffect(.replace))
                            Text("פרקים")
                        }
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 112, height: 54)
                        .glassKey(Capsule())
                    }
                    .buttonStyle(TileStyle())
                    .accessibilityLabel(choosing ? "סגירת רשימת הפרקים" : "בחירת פרק ידנית")
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
            }
            .frame(maxWidth: Pad.on ? 620 : .infinity)
            .padding(.horizontal, 20)
            .padding(.top, 4)
            .padding(.bottom, 10)
        }
        .contentShape(Rectangle())
        .gesture(PullDown(atTop: atTop, changed: pulling, ended: { go in
            pulling(0)
            if go { pulledDown() }
        }))
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(isPresented: $showTrailer) {
            if let trailer { TrailerSheet(trailer: trailer, title: match.title) }
        }
    }

    /// The picture runs to the edges, under the back button, and melts into the page.
    private var hero: some View {
        // One picture all along: the poster's colors, blurred, until the wide picture takes its place.
        // It lies over an empty place of the right size: a picture that fills a height is wider than the screen, and as the content itself
        // it would stretch the whole page with it.
        Color.clear
            .frame(height: Pad.on ? 500 : 306)
            .overlay {
                Poster(url: backdrop ?? match.poster, bare: true)
                    .blur(radius: backdrop == nil && !noBackdrop ? 26 : 0, opaque: true)
                    .overlay(Color.black.opacity(backdrop != nil ? 0 : noBackdrop ? 0.15 : 0.35))
            }
            .clipped()
            .mask {
                // It melts slowly, with no line where it ends.
                LinearGradient(stops: [.init(color: .black, location: 0.42), .init(color: .black.opacity(0.86), location: 0.56), .init(color: .black.opacity(0.55), location: 0.7),
                                       .init(color: .black.opacity(0.24), location: 0.83), .init(color: .black.opacity(0.07), location: 0.93), .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                HStack(alignment: .bottom, spacing: 16) {
                    Poster(url: match.poster, points: Pad.on ? 170 : 98)
                        .frame(width: Pad.on ? 170 : 98, height: Pad.on ? 255 : 147)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .shadow(radius: 10)
                        .opacity(posterVisible ? 1 : 0)
                        .spot(posterSpot ?? "title.other")
                    TitleLogo(art: logo)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.bottom, 8)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 6)
            }
    }

    /// Trailer, "want to watch" and the votes that teach the suggestions.
    private var actions: some View {
        HStack(spacing: 8) {
            if let trailer {
                Button {
                    Haptics.click()
                    showTrailer = true
                } label: {
                    Label(trailer.hebrew ? "טריילר בעברית" : "טריילר", systemImage: "play.rectangle.fill")
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .clearGlass(Capsule())
                }
                .buttonStyle(TileStyle())
                .transition(.opacity)
            }
            Button {
                Haptics.tick()
                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { favorites.toggle(match) }
            } label: {
                Image(systemName: "star.fill")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(favorites.contains(match) ? .black : .white)
                    .frame(width: 44, height: 44)
                    .clearGlass(Circle(), lit: favorites.contains(match) ? .yellow : nil)
            }
            .buttonStyle(TileStyle())
            .accessibilityLabel("מועדפים")
            vote("bookmark.fill", .want, .green, "רוצה לראות")
            vote("hand.thumbsup.fill", .liked, .green, "אהבתי")
            vote("hand.thumbsdown.fill", .disliked, .red, "לא אהבתי")
            if trailer == nil { Spacer(minLength: 0) }
        }
    }

    private func vote(_ symbol: String, _ v: Taste.Vote, _ color: Color, _ name: String) -> some View {
        let on = taste.vote(for: match) == v
        return Button {
            if on { Haptics.tick() } else if v == .liked { Haptics.liked() } else if v == .want { Haptics.saved() } else { Haptics.click() }
            withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { taste.set(on ? nil : v, for: match) }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(on ? .black : .white)
                .frame(width: 44, height: 44)
                .clearGlass(Circle(), lit: on ? color : nil)
        }
        .buttonStyle(TileStyle())
        .accessibilityLabel(name)
    }

    /// A series has the key from the first moment, also while the net is slow.
    private var hasEpisodes: Bool { match.type == "series" && match.tmdb != nil && !(known && seasons.isEmpty) }

    private var faces: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("שחקנים").font(.title3.bold()).padding(.horizontal, 20)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(cast) { a in
                        let place = "face.\(match.id).\(a.id)"
                        let name = HebrewText.isHebrew(a.name) ? a.name : Person.name(a.id) ?? a.name
                        Button { person?(.init(id: a.id, name: name, face: a.face, source: place)) } label: {
                            VStack(spacing: 7) {
                                Poster(url: a.face).frame(width: Pad.size(72), height: Pad.size(72)).clipShape(Circle())
                                    .overlay(Circle().strokeBorder(.white.opacity(0.12), lineWidth: 0.7))
                                    .spot(place)
                                VStack(spacing: 2) {
                                    Text(name).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.9)).lineLimit(2)
                                    if let part = a.part { Text(part).font(.caption2).foregroundStyle(.white.opacity(0.5)).lineLimit(2).transition(.opacity) }
                                }
                                .multilineTextAlignment(.center)
                            }
                            .frame(width: Pad.size(80))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(TileStyle())
                        .allowsHitTesting(person != nil)
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .frame(height: Pad.size(72) + 70)
        }
    }

    private var more: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("עוד בסגנון הזה").font(.title3.bold()).padding(.horizontal, 20)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(alike) { m in
                        let place = "more.\(match.id).\(m.id)"
                        Button { another?(m, place) } label: {
                            Color(white: 0.13).frame(width: Pad.size(116), height: Pad.size(174))
                                .overlay { Poster(url: m.poster, points: Pad.size(115)) }
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .spot(place)
                        }
                        .buttonStyle(TileStyle())
                        .accessibilityLabel(m.title)
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .frame(height: Pad.size(174))
        }
    }

    /// "Scott Lang / Ant-Man (voice)" → "Scott Lang"
    private static func part(_ s: String?) -> String? {
        guard let s, let first = s.replacingOccurrences(of: #"\s*\([^)]*\)"#, with: "", options: .regularExpression).components(separatedBy: "/").first?.trimmingCharacters(in: .whitespaces),
              !first.isEmpty, first.range(of: "^(self|himself|herself|עצמו|עצמה)\\b", options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
        return first
    }
    /// The parts are written in English there. A few at a time, and what can't be put in Hebrew stays as it is.
    private func partsInHebrew() async {
        let left = cast.filter { $0.part.map { !HebrewText.isHebrew($0) } ?? false }
        for start in stride(from: 0, to: left.count, by: 4) {
            let new = await withTaskGroup(of: (Int, String?).self) { g in
                for a in left[start..<min(start + 4, left.count)] { g.addTask { (a.id, await HebrewText.name(a.part ?? "")) } }
                var out: [Int: String] = [:]
                for await (id, s) in g { if let s, s.range(of: "[A-Za-z]", options: .regularExpression) == nil { out[id] = s } }
                return out
            }
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { for i in cast.indices { if let s = new[cast[i].id] { cast[i].part = s } } }
        }
    }

    /// 159 → "2 שעות ו־39 דקות"
    private static func long(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        let hours = h == 0 ? nil : h == 1 ? "שעה" : h == 2 && m == 0 ? "שעתיים" : "\(h) שעות"
        guard m > 0 else { return hours ?? "" }
        guard let hours else { return m == 1 ? "דקה" : "\(m) דקות" }
        return hours + (m == 1 ? " ודקה" : " ו־\(m) דקות")
    }

    /// A wide picture: the title's own, any other of it, one from its last episodes, or the trailer's.
    private func wide(_ path: String, kind: String, id: Int) async -> URL? {
        func ready(_ address: String) async -> URL? {
            guard let u = URL(string: address), let i = await Pictures.shared.load(u), i.size.width * i.scale > 400 else { return nil }
            return u
        }
        func tmdb(_ file: Any?) async -> URL? {
            guard let f = file as? String else { return nil }
            return await ready("https://image.tmdb.org/t/p/w780\(f)")
        }
        var d = await TMDB.get(path + "?language=he-IL")
        if d == nil { d = await TMDB.get(path + "?language=he-IL") }        // the network hiccuped
        if let u = await tmdb(d?["backdrop_path"]) { return u }
        let more = (await TMDB.get(path + "/images"))?["backdrops"] as? [[String: Any]] ?? []
        for b in more.prefix(2) { if let u = await tmdb(b["file_path"]) { return u } }
        if kind == "tv", let d {
            for s in Episodes.seasons(in: d).suffix(2).reversed() {
                let list = (await TMDB.get("/tv/\(id)/season/\(s)"))?["episodes"] as? [[String: Any]] ?? []
                if let still = list.compactMap({ $0["still_path"] as? String }).first, let u = await tmdb(still) { return u }
            }
        }
        if let t = await Trailer.find(kind: kind, id: id) { return await ready("https://i.ytimg.com/vi/\(t.id)/maxresdefault.jpg") }
        return nil
    }

    private func load() async {
        overview = match.overview.flatMap { $0.isEmpty ? nil : $0 }
        defer { loaded = true }
        guard let id = match.tmdb else { return }
        let kind = match.type == "series" ? "tv" : "movie"
        let path = "/\(kind)/\(id)"
        Task {
            let t = await Trailer.find(kind: kind, id: id)
            withAnimation { trailer = t }
        }
        Task {
            // Asked on its own, so that nothing else can hold the picture back. Mostly it is known from the list the title was on.
            var u: URL?
            // The one that is known already stands there at once, small if need be. A scene of the film takes its place when it was chosen, once for each title.
            @MainActor func show(_ new: URL) { withAnimation(.easeOut(duration: backdrop == nil ? 0.25 : 0.7)) { backdrop = new; noBackdrop = false } }
            @MainActor func scene() -> URL? { Scenes.known(match.id).flatMap { $0.isEmpty ? nil : URL(string: "https://image.tmdb.org/t/p/w780\($0)") } }
            if let known = scene() ?? Backdrops.shared.url(match.id) {
                if Pictures.shared.ready(known) == nil, let small = Poster.sized(known, 300) {
                    let quick = Task { if await Pictures.shared.load(small) != nil, backdrop == nil, !Task.isCancelled { show(small) } }
                    if await Pictures.shared.load(known) != nil { u = known }
                    quick.cancel()
                } else { u = known }
            }
            if u == nil { u = await wide(path, kind: kind, id: id) }
            if let u { show(u) } else { withAnimation(.easeOut(duration: 0.25)) { noBackdrop = backdrop == nil } }
            if Scenes.known(match.id) == nil {
                await Scenes.choose(match, path)
                if let s = scene(), s != u, await Pictures.shared.load(s) != nil { u = s; show(s) }
            }
            // A light one first, and in a moment the sharp one in its place.
            if let u, let sharp = Poster.sized(u, 1280), sharp != u, await Pictures.shared.load(sharp) != nil { backdrop = sharp }
        }
        // A page without its details has no length, no episodes and no trailer. As long as it is open they are asked for again.
        var details: [String: Any]?, pause = 1.5
        for _ in 0..<9 {
            details = await TMDB.get(path + "?language=he-IL&append_to_response=images,credits,recommendations&include_image_language=he,en,null")
            guard details == nil, !Task.isCancelled else { break }
            loaded = true
            try? await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000))
            pause = min(12, pause * 1.7)
        }
        logo = TitleLogo.pick(details?["images"])
        TitleLogo.remember(logo, for: match)
        guard let d = details else { return }
        withAnimation(.easeOut(duration: 0.3)) {
            if let o = d["overview"] as? String, !o.isEmpty { overview = o }
            rating = d["vote_average"] as? Double ?? 0
            genres = (d["genres"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }.joined(separator: " · ")
            if let m = d["runtime"] as? Int, m > 0 { facts = [Self.long(m)] }
            if kind == "tv" { seasons = Episodes.seasons(in: d) }
            if let n = d["number_of_seasons"] as? Int, n > 0 { facts = [n == 1 ? "עונה אחת" : "\(n) עונות"] }
            known = true
        }
        if pause > 1.5, trailer == nil {            // the net was gone, so the trailer wasn't found either
            Task {
                let t = await Trailer.find(kind: kind, id: id)
                withAnimation { if trailer == nil { trailer = t } }
            }
        }
        let people = ((d["credits"] as? [String: Any])?["cast"] as? [[String: Any]] ?? []).compactMap { a -> Star? in
            guard let id = a["id"] as? Int, let name = a["name"] as? String, let face = a["profile_path"] as? String,
                  let u = URL(string: "https://image.tmdb.org/t/p/w185\(face)") else { return nil }
            return Star(id: id, name: name, face: u, part: Self.part(a["character"] as? String))
        }
        func titles(_ v: Any?) -> [MediaMatch] { ((v as? [String: Any])?["results"] as? [[String: Any]] ?? []).compactMap { Candidate($0, kind: kind) }.filter(\.close).map(\.match) }
        var near = titles(d["recommendations"])
        if near.count < 6 { near += titles(await TMDB.get(path + "/similar?language=he-IL")) }
        var met = Set([match.id])
        near = near.filter { met.insert($0.id).inserted }
        met = []
        withAnimation(.easeOut(duration: 0.3)) {
            var ids = Set<Int>()
            cast = Array(people.filter { ids.insert($0.id).inserted }.prefix(14))
            alike = Array(near.prefix(14))
        }
        Task { await partsInHebrew() }
        if overview == nil, let en = await TMDB.get(path + "?language=en-US"),
           let o = en["overview"] as? String, !o.isEmpty {
            overview = o
            if let he = await HebrewText.translate(o) { withAnimation(.easeInOut(duration: 0.3)) { overview = he } }
        }
    }
}

private struct FavoriteDrop: DropDelegate {
    let target: String
    @Binding var dragged: String?

    func dropEntered(info: DropInfo) {
        guard let id = dragged, id != target else { return }
        Haptics.tick()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { Favorites.shared.put(id, at: target) }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }

    func performDrop(info: DropInfo) -> Bool {
        dragged = nil
        return true
    }
}

/// Drag to put the favorites in order.
private struct ArrangeFavorites: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var favorites = Favorites.shared

    var body: some View {
        NavigationStack {
            List {
                ForEach(favorites.items) { m in
                    HStack(spacing: 14) {
                        Poster(url: m.poster, points: 40).frame(width: 40, height: 60).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        Text(m.title).lineLimit(2)
                    }
                }
                .onMove { favorites.move(from: $0, to: $1) }
                .onDelete { favorites.remove(at: $0) }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("סידור המועדפים")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("סיום") { dismiss() } } }
        }
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }
}

/// How to use Siri + the auto-play option.
struct SiriSettings: View {
    @EnvironmentObject var store: Store
    @AppStorage("playInPopcorn") private var inPopcorn = false
    @ObservedObject private var library = MovieLibrary.shared
    @State private var showSearch = false

    var body: some View {
        Form {
            Section {
                Button { showSearch = true } label: {
                    Label("חיפוש והפעלה של סרט עכשיו", systemImage: "magnifyingglass")
                }
                Toggle("לנגן בפופקורן שבסטרימר, בלי Nuvio", isOn: $inPopcorn)
                if !inPopcorn {
                Toggle("ללחוץ \"נגן\" אוטומטית אחרי הפתיחה", isOn: $store.siriAutoPlay)
                if store.siriAutoPlay && store.useADB {
                    Toggle("לזהות את כפתור \"נגן\" במסך (מומלץ)", isOn: $store.playRescue)
                }
                if store.siriAutoPlay && !(store.useADB && store.playRescue) {
                    VStack(alignment: .leading) {
                        Text("המתנה לפני \"נגן\" כש-Nuvio סגור: \(Int(store.siriDelayCold)) שנ׳")
                        Slider(value: $store.siriDelayCold, in: 3...20, step: 1)
                        Text("כש-Nuvio כבר פתוח: \(Int(store.siriDelayWarm)) שנ׳")
                        Slider(value: $store.siriDelayWarm, in: 1...12, step: 1)
                    }
                }
                }
            } footer: {
                Text(inPopcorn ? "השלט פותח את הסרט ישר בנגן של פופקורן, והוא מוצא את המקור לבד." : "השלט פותח את דף הסרט ב-Nuvio (בלי לסגור אותו). עם זיהוי במסך הוא מחכה שכפתור \"נגן\" יופיע – גם אם הדף נטען לאט – ולוחץ. בלי זיהוי הוא לוחץ אחרי ההמתנה שנקבעה. כדי ש-Nuvio לא ישאל \"מי צופה?\": ב-Nuvio ← הגדרות ← מתקדם ← \"זכירת הפרופיל האחרון\".")
            }

            Section {
                phrase("היי סירי, בדיקת קול עם שלט", "בדיקה: אם סירי עונה \"השלט שומע אותך ✓\" – סירי מגיעה לאפליקציה בעברית.")
                phrase("היי סירי, שלט הקרנה דדפול שתיים", "ניסיוני: משפט אחד לסרט שברשימה. אפשר גם \"שלט תקרין את …\". לא \"תפעילי…\" – את זה Apple Music לוקחת.")
                phrase("היי סירי, תפעילי סרט", "הקיצור האישי שלך – עובד לכל שם.")
                phrase("היי סירי, שלט פתח את Nuvio", "פותח כל אפליקציה מהגישה המהירה.")
                phrase("היי סירי, שלט נגן/השהה", "גם: הדלקה/כיבוי, בית, חזרה, השתקה, הגבר, הנמך.")
            } header: {
                Text("מה להגיד לסירי")
            }

            Section {
                LabeledContent("סרטים וסדרות ברשימה", value: "\(library.all.count)")
                Button {
                    Task { await library.rebuild() }
                } label: {
                    HStack {
                        Label("רענון הרשימה עכשיו", systemImage: "arrow.clockwise")
                        if library.building { Spacer(); ProgressView() }
                    }
                }
                .disabled(library.building)
            } header: {
                Text("הרשימה של סירי")
            } footer: {
                Text("כדי שסירי תבין שם בלי לשאול, הוא צריך להיות ברשימה. היא נבנית אוטומטית (בעברית ובאנגלית) מ: סרטים וסדרות פופולריים ומוכרים מכל הזמנים (צריך מפתח TMDB), מה שצפית בו ורשימת הצפייה שלך ב-Trakt, וכל מה שהוספת עם 🎤 בחיפוש. מתרעננת לבד כל 3 ימים.")
            }

            Section {
                Text("לחיצה אחת ושם הסרט – בלי שאלות:\n1. \"קיצורים\" ← ＋ ← הוסף פעולה ← \"הכתבת טקסט\" (Dictate Text).\n2. הוסף פעולה ← \"שלט\" ← \"הפעל סרט ב-Nuvio\" ← בשדה הכחול בחר \"טקסט מוכתב\".\n3. תן שם לקיצור, למשל \"סרט בטלוויזיה\".\n4. הגדרות האייפון ← כפתור הפעולה ← קיצור ← בחר אותו (או: נגישות ← מגע ← הקשה מאחור).\nמעכשיו: לוחצים על כפתור הפעולה ואומרים רק \"דדפול שתיים\".")
                    .font(.callout)
            } header: {
                Text("כפתור הפעולה – לכל סרט")
            }

            Section {
                Text("1. אפליקציית \"קיצורים\" ← ＋ (קיצור חדש).\n2. \"הוסף פעולה\" ← חפש \"שלט\" ← בחר \"הפעל סרט ב-Nuvio\".\n3. לחץ על השדה הכחול \"סרט או סדרה\" ← בחר \"שאל בכל פעם\".\n4. למעלה, לחץ על שם הקיצור ← \"שינוי שם\" ← כתוב: תפעילי סרט.\n\nמעכשיו: \"היי סירי, תפעילי סרט\" ← סירי: \"איזה סרט או סדרה להפעיל?\" ← \"לוקי\". עובד לכל שם, גם כזה שלא ברשימה.\n\nלסרט קבוע במשפט אחד: אותו דבר, אבל בשלב 3 בוחרים את הסרט, ובשלב 4 קוראים לקיצור למשל \"תפעילי לוקי\".")
                    .font(.callout)
            } header: {
                Text("קיצור אישי – הכי אמין")
            }
        }
        .navigationTitle("Siri")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showSearch) { MovieSearchView() }
    }

    private func phrase(_ p: String, _ d: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("“\(p)”").font(.headline)
            Text(d).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

#if DEBUG
extension MovieSearchView {
    init(demoQuery: String) { self.init(); _query = State(initialValue: demoQuery) }

    /// Asks about the latest title and says yes, like a person would.
    func demoLaunch() async {
        guard UserDefaults.standard.string(forKey: "demo") == "launch", let m = recent.items.first else { return }
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        flow.ask(m, always: true)
        try? await Task.sleep(nanoseconds: 3_000_000_000)
        flow.asking = nil
        flow.start(m)
    }
}
#endif
