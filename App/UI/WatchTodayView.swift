import SwiftUI

/// "מה רואים היום?" – swipe suggestions made for you, or wander through the discovery page.
struct WatchTodayView: View {
    enum Tab: String { case forYou, discover }

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var taste = Taste.shared
    @StateObject private var flow = PlayFlow()
    @AppStorage("watchTab") private var tab: Tab = .forYou
    @AppStorage("tasteStarted") private var started = false
    @AppStorage("watchKind") private var kind: WatchKind = .movie
    @Namespace private var zoom
    @State private var zoomID = ""
    @State private var path = NavigationPath()
    @State private var editingTaste = false

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if !started {
                    TastePicker(first: true) { withAnimation { started = true } }
                } else {
                    VStack(spacing: 0) {
                        if tab == .forYou {
                            DeckView(kind: kind, zoom: zoom, open: open, play: { flow.ask($0) })
                        } else {
                            DiscoverView(kind: kind, zoom: zoom, open: open).id(kind)
                        }
                        Picker("", selection: $tab.animation(.easeInOut(duration: 0.2))) {
                            Text("בשבילי").tag(Tab.forYou)
                            Text("גילוי").tag(Tab.discover)
                        }
                        .pickerStyle(.segmented)
                        .controlSize(.large)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                    }
                }
            }
            .navigationTitle(started ? "מה רואים היום?" : "מה אהבת?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if started {
                    ToolbarItem(placement: .principal) {
                        Picker("", selection: $kind) {
                            ForEach(WatchKind.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 190)
                    }
                    ToolbarItem(placement: .cancellationAction) {
                        Button { path.append("list") } label: { Image(systemName: "bookmark") }
                            .accessibilityLabel("הרשימה שלי")
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button { editingTaste = true } label: { Image(systemName: "heart.text.square") }
                            .accessibilityLabel("הטעם שלי")
                    }
                }
            }
            .navigationDestination(for: MediaMatch.self) { m in
                TitlePage(match: m, busy: flow.showing != nil) { flow.ask(m, episode: $0, always: $0 != nil) }
                    .navigationTransition(.zoom(sourceID: zoomID, in: zoom))
            }
            .navigationDestination(for: String.self) { _ in MyListView(zoom: zoom, open: open) }
        }
        .playFlow(flow) {
            if let m = flow.lastStarted { taste.removeFromDeck(m.id) }
            dismiss()
        }
        .sheet(isPresented: $editingTaste) { TasteView() }
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }

    /// The picture that was tapped grows into the title page.
    private func open(_ m: MediaMatch, from source: String) {
        zoomID = source
        path.append(m)
    }
}

/// Everything saved with a swipe to the right.
private struct MyListView: View {
    let zoom: Namespace.ID
    let open: (MediaMatch, String) -> Void
    @ObservedObject private var taste = Taste.shared
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)

    var body: some View {
        ScrollView {
            if taste.wantList.isEmpty {
                VStack(spacing: 12) {
                    Text("🔖").font(.system(size: 60))
                    Text("הרשימה ריקה").font(.headline)
                    Text("החלקה ימינה על כרטיס שומרת אותו כאן").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 140)
            }
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(taste.wantList) { m in
                    Button { open(m, "list" + m.id) } label: {
                        Color(white: 0.13)
                            .aspectRatio(2 / 3, contentMode: .fit)
                            .overlay { Poster(url: m.poster, points: 115) }
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .matchedTransitionSource(id: "list" + m.id, in: zoom)
                    }
                    .buttonStyle(TileStyle())
                    .contextMenu {
                        Button("הסרה מהרשימה", role: .destructive) { withAnimation { taste.set(nil, for: m) } }
                    }
                }
            }
            .padding(20)
        }
        .navigationTitle("הרשימה שלי")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - swipe deck

private struct DeckView: View {
    let kind: WatchKind
    let zoom: Namespace.ID
    let open: (MediaMatch, String) -> Void
    let play: (MediaMatch) -> Void

    @ObservedObject private var taste = Taste.shared
    @AppStorage("deckSwipes") private var swipes = 0
    @AppStorage("filterOrder") private var order = ""
    @AppStorage("filterHidden") private var hiddenFilters = ""
    @State private var arranging = false
    @Namespace private var pill
    @State private var filter: WatchFilter = .all
    @State private var drag: CGSize = .zero
    @State private var leaving = false
    @State private var last: Candidate?
    @State private var rating: Candidate?

    var body: some View {
        VStack(spacing: 12) {
            filters
            ZStack {
                if taste.deck.isEmpty {
                    if taste.loadingDeck {
                        SkeletonCard().transition(.opacity)
                    } else {
                        VStack(spacing: 16) {
                            Text("נגמרו ההצעות כאן").font(.headline)
                            CardButton(title: "עוד הצעות", primary: true) { reload() }.frame(width: 200)
                        }
                    }
                }
                ForEach(Array(taste.deck.prefix(3).enumerated()).reversed(), id: \.element.id) { i, c in
                    card(c, depth: i)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.spring(response: 0.5, dampingFraction: 0.82), value: taste.deck.isEmpty)
            .environment(\.layoutDirection, .leftToRight)
            if swipes < 6 {
                Text("ימינה 👍  ·  שמאלה 👎  ·  למעלה להפעלה")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            buttons
        }
        .padding(.top, 6)
        .background { Ambient(url: taste.deck.first?.match.poster) }
        .task { await taste.loadDeck(filter, kind) }
        .onChange(of: kind) { _, _ in changed() }
        .onChange(of: hiddenFilters) { _, _ in if !shownFilters.contains(filter) { filter = .all } }
        .sheet(isPresented: $arranging) { ArrangeFilters() }
        .onChange(of: filter) { _, _ in changed() }
        .actionCard(isPresented: Binding(get: { rating != nil }, set: { if !$0 { rating = nil } })) {
            if let c = rating {
                VStack(spacing: 18) {
                    CardTitle(title: "איך היה \(c.match.title)?").riseIn(0)
                    HStack(spacing: 10) {
                        CardButton(title: "👍 אהבתי", primary: true) { finishRating(c, .liked) }
                        CardButton(title: "👌 סביר") { finishRating(c, .seen) }
                        CardButton(title: "👎 לא") { finishRating(c, .disliked) }
                    }
                    .riseIn(1)
                }
            }
        }
    }

    private var shownFilters: [WatchFilter] { WatchFilter.arranged(order: order, hidden: hiddenFilters) }

    private func changed() {
        last = nil
        drag = .zero
        Task { await taste.loadDeck(filter, kind) }
    }

    private var filters: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(shownFilters) { f in
                        Button {
                            Haptics.tick()
                            withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                                filter = f
                                proxy.scrollTo(f.id, anchor: .center)
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text(f.emoji)
                                Text(f.title)
                            }
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(filter == f ? .black : .white)
                            .padding(.horizontal, 16)
                            .frame(height: 38)
                            .background(Capsule().fill(Color.white.opacity(0.1)))
                            .background {
                                // One white pill that glides to the chosen category.
                                if filter == f { Capsule().fill(.white).matchedGeometryEffect(id: "pill", in: pill) }
                            }
                        }
                        .buttonStyle(TileStyle())
                        .id(f.id)
                    }
                    Button { arranging = true } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 46, height: 38)
                            .background(Capsule().fill(Color.white.opacity(0.1)))
                    }
                    .buttonStyle(TileStyle())
                    .accessibilityLabel("סידור הקטגוריות")
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
        }
    }

    @ViewBuilder
    private func card(_ c: Candidate, depth: Int) -> some View {
        let top = depth == 0
        // While the top card leaves, the ones behind move into its place.
        let pull = min(1, max(abs(drag.width), -drag.height) / 260)
        let back = CGFloat(depth) - pull
        SwipeCard(candidate: c, drag: top ? drag : .zero)
            .matchedTransitionSource(id: "deck" + c.id, in: zoom)
            .scaleEffect(top ? 1 : 1 - back * 0.055)
            .offset(y: top ? 0 : back * 16)
            .brightness(top ? 0 : -0.12 * Double(back))
            .offset(x: top ? drag.width : 0, y: top ? drag.height * (drag.height < 0 ? 0.9 : 0.3) : 0)
            .rotation3DEffect(.degrees(top ? Double(drag.width / 16) : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
            .rotationEffect(.degrees(top ? Double(drag.width / 30) : 0), anchor: .bottom)
            .transition(.asymmetric(insertion: .offset(y: 50).combined(with: .scale(scale: 0.9)).combined(with: .opacity),
                                    removal: .identity))
            .allowsHitTesting(top && !leaving)
            .onTapGesture { open(c.match, "deck" + c.id) }
            .gesture(
                DragGesture(minimumDistance: 10)
                    .onChanged { drag = $0.translation }
                    .onEnded { v in
                        let x = v.translation.width + v.predictedEndTranslation.width * 0.25
                        let up = -(v.translation.height + v.predictedEndTranslation.height * 0.25)
                        if up > 150 && up > abs(x) * 1.2 {
                            swipes += 1
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { drag = .zero }
                            play(c.match)
                        } else if x > 130 { fly(c, .want) } else if x < -130 { fly(c, .skip) } else {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { drag = .zero }
                        }
                    }
            )
    }

    private var buttons: some View {
        let c = taste.deck.first
        return HStack(spacing: 14) {
            round("arrow.uturn.backward", 46, .secondary) {
                if let l = last { withAnimation(.spring) { taste.undo(l) }; last = nil }
            }
            .opacity(last == nil ? 0.3 : 1)
            .disabled(last == nil)
            round("xmark", 60, .red) { if let c { fly(c, .skip) } }
            round("play.fill", 72, .white) { if let c { play(c.match) } }
            round("bookmark.fill", 60, .green) { if let c { fly(c, .want) } }
            round("eye.fill", 46, .secondary) { rating = c }
        }
        .environment(\.layoutDirection, .leftToRight)
        .opacity(c == nil ? 0.3 : 1)
        .disabled(leaving)
    }

    private func round(_ symbol: String, _ size: CGFloat, _ color: Color, _ action: @escaping () -> Void) -> some View {
        Button {
            Haptics.click()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size * 0.38, weight: .bold))
                .foregroundStyle(color)
                .frame(width: size, height: size)
                .glassKey(Circle())
        }
        .buttonStyle(TileStyle())
    }

    private func fly(_ c: Candidate, _ vote: Taste.Vote) {
        guard !leaving else { return }
        leaving = true
        Haptics.tap()
        withAnimation(.easeIn(duration: 0.22)) {
            drag = CGSize(width: vote == .want ? 620 : -620, height: drag.height)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.23) { done(c, vote) }
    }

    private func finishRating(_ c: Candidate, _ vote: Taste.Vote) {
        rating = nil
        done(c, vote)
    }

    private func done(_ c: Candidate, _ vote: Taste.Vote) {
        taste.swipe(c, vote)
        last = c
        drag = .zero
        leaving = false
        swipes += 1
        // Running low: choose again, now with what was just learned.
        if taste.deck.count < 4 && !taste.loadingDeck { reload() }
    }

    private func reload() { Task { await taste.loadDeck(filter, kind) } }
}

private struct SwipeCard: View {
    let candidate: Candidate
    let drag: CGSize

    private var sideways: Bool { abs(drag.width) >= -drag.height }
    private var bigPoster: URL? {
        candidate.match.poster.flatMap { URL(string: $0.absoluteString.replacingOccurrences(of: "/w342/", with: "/w780/")) }
    }

    var body: some View {
        let m = candidate.match
        Color(white: 0.13)
            .aspectRatio(2 / 3, contentMode: .fit)
            .overlay { Poster(url: bigPoster) }
            .overlay {
                LinearGradient(colors: [.clear, .black.opacity(0.92)], startPoint: UnitPoint(x: 0.5, y: 0.5), endPoint: .bottom)
            }
            .overlay(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    if let r = candidate.reason {
                        Text(r)
                            .font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Color.white.opacity(0.2)))
                            .lineLimit(1)
                    }
                    Text(m.title).font(.system(size: 26, weight: .bold)).lineLimit(2)
                    HStack(spacing: 8) {
                        if candidate.votes > 20 {
                            Label(String(format: "%.1f", candidate.rating), systemImage: "star.fill").foregroundStyle(.yellow)
                        }
                        Text([m.year, m.type == "series" ? "סדרה" : "סרט"].compactMap { $0 }.joined(separator: " · "))
                    }
                    .font(.subheadline.weight(.medium))
                    if let o = m.overview, !o.isEmpty {
                        Text(o).font(.footnote).foregroundStyle(.white.opacity(0.75)).lineLimit(2)
                    }
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .environment(\.layoutDirection, .rightToLeft)
            }
            .overlay { mark("👍", drag.width) }
            .overlay { mark("👎", -drag.width) }
            .overlay {
                VStack(spacing: 8) {
                    Image(systemName: "play.circle.fill").font(.system(size: 78)).foregroundStyle(.white)
                    Text("להפעיל בטלוויזיה").font(.system(size: 20, weight: .heavy)).foregroundStyle(.white)
                }
                .scaleEffect(min(1.15, 0.6 + max(0, -drag.height) / 260))
                .opacity(sideways ? 0 : Double(-drag.height / 130))
                .shadow(color: .black, radius: 16)
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(.white.opacity(0.12)))
            .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    /// Grows with the finger, so it is clear what letting go will do.
    private func mark(_ emoji: String, _ pull: CGFloat) -> some View {
        let p = sideways ? min(1, max(0, pull) / 120) : 0
        return Text(emoji)
            .font(.system(size: 92))
            .scaleEffect(0.6 + 0.4 * p)
            .opacity(Double(p))
            .shadow(color: .black.opacity(0.5), radius: 14)
    }
}

/// The poster's own colors, soft and dark, behind the cards.
private struct Ambient: View {
    let url: URL?
    private var small: URL? {
        url.flatMap { URL(string: $0.absoluteString.replacingOccurrences(of: "/w342/", with: "/w92/")) }
    }

    var body: some View {
        ZStack {
            if let small {
                AsyncImage(url: small, transaction: Transaction(animation: .easeInOut(duration: 0.6))) { phase in
                    if let img = phase.image { img.resizable().transition(.opacity) } else { Color.clear }
                }
                .id(small)
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.6), value: small)
        .blur(radius: 50, opaque: true)
        .opacity(0.45)
        .overlay(LinearGradient(colors: [.black.opacity(0.35), .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

/// Drag to reorder the categories; the eye hides one.
private struct ArrangeFilters: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("filterOrder") private var order = ""
    @AppStorage("filterHidden") private var hidden = ""

    private var all: [WatchFilter] { WatchFilter.arranged(order: order, hidden: "") }
    private var off: Set<String> { Set(hidden.split(separator: ",").map(String.init)) }

    var body: some View {
        NavigationStack {
            List {
                ForEach(all) { f in
                    HStack(spacing: 14) {
                        Text(f.emoji).font(.title3)
                        Text(f.title)
                        Spacer()
                        if f != .all {
                            Button {
                                Haptics.tick()
                                var o = off
                                if o.remove(f.rawValue) == nil { o.insert(f.rawValue) }
                                withAnimation { hidden = o.sorted().joined(separator: ",") }
                            } label: {
                                Image(systemName: off.contains(f.rawValue) ? "eye.slash" : "eye")
                                    .foregroundStyle(off.contains(f.rawValue) ? .secondary : Color.accentColor)
                                    .contentTransition(.symbolEffect(.replace))
                                    .frame(width: 40, height: 34)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    .opacity(off.contains(f.rawValue) ? 0.45 : 1)
                }
                .onMove { from, to in
                    var list = all
                    list.move(fromOffsets: from, toOffset: to)
                    order = list.map(\.rawValue).joined(separator: ",")
                }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("סידור הקטגוריות")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("איפוס") { withAnimation { order = ""; hidden = "" } }
                }
                ToolbarItem(placement: .confirmationAction) { Button("סיום") { dismiss() } }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }
}

/// Holds the card's place while suggestions load; a soft light passes over it.
private struct SkeletonCard: View {
    @State private var pass = false

    var body: some View {
        RoundedRectangle(cornerRadius: 28, style: .continuous)
            .fill(Color.white.opacity(0.06))
            .aspectRatio(2 / 3, contentMode: .fit)
            .overlay(alignment: .bottomTrailing) {
                VStack(alignment: .trailing, spacing: 12) {
                    Capsule().frame(width: 170, height: 22)
                    Capsule().frame(width: 110, height: 13)
                    Capsule().frame(width: 230, height: 11)
                }
                .foregroundStyle(Color.white.opacity(0.08))
                .padding(22)
            }
            .overlay {
                GeometryReader { g in
                    LinearGradient(colors: [.clear, .white.opacity(0.07), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: g.size.width * 0.7)
                        .offset(x: pass ? g.size.width * 1.1 : -g.size.width * 0.8)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .onAppear {
                withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: false)) { pass = true }
            }
    }
}

// MARK: - discovery

private struct DiscoverView: View {
    let kind: WatchKind
    let zoom: Namespace.ID
    let open: (MediaMatch, String) -> Void
    @ObservedObject private var taste = Taste.shared
    @State private var more: [Candidate] = []
    @State private var page = 0
    @State private var loadingMore = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                let mine = taste.wantList.filter { $0.type == kind.rawValue }
                if !mine.isEmpty { rail("mine", "הרשימה שלי", mine) }
                if taste.rails.isEmpty {
                    ProgressView().controlSize(.large).frame(maxWidth: .infinity).padding(.vertical, 120)
                }
                ForEach(taste.rails) { r in rail(r.id, r.title, r.items.map(\.match)) }
                if !taste.rails.isEmpty {
                    Text("עוד לגלות").font(.title3.bold()).padding(.horizontal, 20)
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(more) { c in
                            tile(c.match, in: "more", width: nil)
                                .onAppear { if c.id == more.last?.id { loadMore() } }
                        }
                    }
                    .padding(.horizontal, 20)
                    ProgressView().frame(maxWidth: .infinity).onAppear { loadMore() }
                }
            }
            .padding(.vertical, 12)
        }
        .scrollIndicators(.hidden)
        .sharpScrollEdges()
        .task { await taste.loadRails(kind) }
    }

    private func rail(_ id: String, _ title: String, _ items: [MediaMatch]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title3.bold()).lineLimit(1).padding(.horizontal, 20)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(items) { m in
                        tile(m, in: id, width: 116)
                            .scrollTransition(axis: .horizontal) { v, phase in
                                v.scaleEffect(phase.isIdentity ? 1 : 0.88).opacity(phase.isIdentity ? 1 : 0.5)
                            }
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .frame(height: 206)
        }
    }

    private func tile(_ m: MediaMatch, in rail: String, width: CGFloat?) -> some View {
        Button { open(m, rail + m.id) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Color(white: 0.13)
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .overlay { Poster(url: m.poster, points: 115) }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .matchedTransitionSource(id: rail + m.id, in: zoom)
                Text(m.title).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
            }
            .frame(width: width)
        }
        .buttonStyle(TileStyle())
    }

    private func loadMore() {
        guard !loadingMore, page < 40 else { return }
        loadingMore = true
        page += 1
        Task {
            let known = Set(more.map(\.id))
            more += await taste.more(kind, page: page).filter { !known.contains($0.id) }
            loadingMore = false
        }
    }
}

// MARK: - taste

/// Tap what you have seen: once = liked, twice = didn't like, third time clears.
struct TastePicker: View {
    let first: Bool
    let done: () -> Void
    @ObservedObject private var taste = Taste.shared
    @State private var titles: [MediaMatch] = []
    @State private var found: [MediaMatch] = []
    @State private var query = ""
    @FocusState private var focused: Bool

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)

    var body: some View {
        VStack(spacing: 0) {
            Text("לחיצה אחת 👍 אהבתי · שתיים 👎 לא אהבתי")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.vertical, 10)
            ScrollView {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(trimmed.count >= 2 ? found : titles) { m in cell(m) }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .sharpScrollEdges()
            BottomSearchField(prompt: "חיפוש סרט או סדרה שראית", text: $query, focused: $focused) { focused = false }
                .padding(.horizontal, 16)
                .padding(.top, 8)
            if first {
                CardButton(title: taste.likedCount < 3 ? "בחר לפחות 3 שאהבת (\(taste.likedCount))" : "המשך · \(taste.likedCount) אהבתי",
                           primary: taste.likedCount >= 3) { done() }
                    .disabled(taste.likedCount < 3)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
            } else {
                Color.clear.frame(height: 10)
            }
        }
        .task { if titles.isEmpty { titles = await taste.famous() } }
        .task(id: trimmed) {
            guard trimmed.count >= 2 else { found = []; return }
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard !Task.isCancelled, let r = await MediaLauncher.liveSearch(trimmed), !Task.isCancelled else { return }
            found = r
        }
    }

    private func cell(_ m: MediaMatch) -> some View {
        let v = taste.vote(for: m)
        return Button {
            Haptics.tick()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.65)) {
                switch v {
                case .liked: taste.set(.disliked, for: m)
                case .disliked: taste.set(nil, for: m)
                default: taste.set(.liked, for: m)
                }
            }
        } label: {
            VStack(spacing: 6) {
                Color(white: 0.13)
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .overlay { Poster(url: m.poster, points: 115) }
                    .overlay { if v == .liked || v == .disliked { Color.black.opacity(0.5) } }
                    .overlay {
                        if v == .liked { Text("👍").font(.system(size: 44)).transition(.scale) }
                        if v == .disliked { Text("👎").font(.system(size: 44)).transition(.scale) }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(v == .liked ? Color.green : (v == .disliked ? .red : .clear), lineWidth: 3)
                    }
                Text(m.title).font(.caption).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
            }
        }
        .buttonStyle(TileStyle())
    }
}

/// Everything the suggestions are based on – add, change or delete.
struct TasteView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var taste = Taste.shared
    @AppStorage("watchKind") private var kind: WatchKind = .movie
    @State private var group: Taste.Vote = .liked
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)
    private let groups: [(Taste.Vote, String)] = [(.liked, "אהבתי"), (.want, "לצפייה"), (.seen, "סביר"),
                                                  (.disliked, "לא אהבתי"), (.skip, "לא עניין")]

    private func items(_ vote: Taste.Vote) -> [MediaMatch] {
        taste.entries.filter { $0.vote == vote && $0.match.type == kind.rawValue }.sorted { $0.date > $1.date }.map(\.match)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                chips.padding(.vertical, 10)
                ScrollView {
                    if items(group).isEmpty {
                        Text(kind == .movie ? "אין כאן עדיין סרטים" : "אין כאן עדיין סדרות")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 120)
                    } else if group == .liked {
                        LazyVStack(alignment: .leading, spacing: 26) {
                            ForEach(taste.likedShelves(kind)) { shelf($0) }
                        }
                        .padding(.vertical, 12)
                    } else {
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(items(group)) { poster($0, group) }
                        }
                        .padding(20)
                    }
                }
                .scrollIndicators(.hidden)
                .sharpScrollEdges()
                .id(group.rawValue + kind.rawValue)
                .transition(.opacity)
            }
            .animation(.easeInOut(duration: 0.2), value: group)
            .animation(.easeInOut(duration: 0.2), value: kind)
            .navigationTitle("הטעם שלי")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("", selection: $kind) {
                        ForEach(WatchKind.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 190)
                }
                ToolbarItem(placement: .cancellationAction) {
                    NavigationLink {
                        TastePicker(first: false) {}
                            .navigationTitle("סרטים שראיתי")
                            .navigationBarTitleDisplayMode(.inline)
                    } label: { Image(systemName: "plus") }
                    .accessibilityLabel("הוספת סרטים וסדרות שראיתי")
                }
                ToolbarItem(placement: .confirmationAction) { Button("סיום") { dismiss() } }
            }
            .task(id: taste.likedCount) { await taste.prepareShelves() }
        }
        .preferredColorScheme(.dark)
    }

    private var chips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(groups, id: \.0) { vote, title in
                    let count = items(vote).count
                    Button {
                        Haptics.tick()
                        group = vote
                    } label: {
                        HStack(spacing: 6) {
                            Text(title)
                            Text("\(count)").foregroundStyle(group == vote ? .black.opacity(0.5) : .white.opacity(0.45))
                        }
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(group == vote ? .black : .white)
                        .padding(.horizontal, 16)
                        .frame(height: 38)
                        .background(Capsule().fill(group == vote ? Color.white : Color.white.opacity(0.1)))
                    }
                    .buttonStyle(TileStyle())
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
    }

    private func shelf(_ s: Taste.Shelf) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(s.title).font(.title3.bold()).padding(.horizontal, 20)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(s.items) { m in
                        poster(m, .liked)
                            .frame(width: 116)
                            .scrollTransition(axis: .horizontal) { v, phase in
                                v.scaleEffect(phase.isIdentity ? 1 : 0.88).opacity(phase.isIdentity ? 1 : 0.5)
                            }
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .frame(height: 174)
        }
    }

    /// Only the poster; a tap opens what can be done with it, under its name.
    private func poster(_ m: MediaMatch, _ vote: Taste.Vote) -> some View {
        Menu {
            Section(m.title) {
                if vote != .liked { Button("אהבתי") { move(m, .liked) } }
                if vote != .seen { Button("סביר") { move(m, .seen) } }
                if vote != .disliked { Button("לא אהבתי") { move(m, .disliked) } }
                Button("מחיקה", role: .destructive) { move(m, nil) }
            }
        } label: {
            Color(white: 0.13)
                .aspectRatio(2 / 3, contentMode: .fit)
                .overlay {
                    if m.poster == nil {
                        Text(m.title).font(.caption2).foregroundStyle(.white).multilineTextAlignment(.center).padding(6)
                    } else {
                        Poster(url: m.poster, points: 115)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .accessibilityLabel(m.title)
    }

    private func move(_ m: MediaMatch, _ vote: Taste.Vote?) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { taste.set(vote, for: m) }
    }
}
