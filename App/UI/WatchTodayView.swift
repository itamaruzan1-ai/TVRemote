import SwiftUI

/// "מה רואים היום?" – swipe suggestions made for you, or wander through the discovery page.
struct WatchTodayView: View {
    enum Tab: String { case forYou, discover }

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var taste = Taste.shared
    @StateObject private var flow = PlayFlow()
    @AppStorage("watchTab") private var tab: Tab = .forYou
    @AppStorage("tasteStarted") private var started = false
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
                            DeckView(open: { path.append($0) }, play: { flow.ask($0) }, showList: { path.append("list") })
                        } else {
                            DiscoverView(open: { path.append($0) })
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
                TitlePage(match: m, busy: flow.showing != nil) { flow.ask(m) }
            }
            .navigationDestination(for: String.self) { _ in MyListView { path.append($0) } }
        }
        .playFlow(flow) {
            if let m = flow.lastStarted { taste.removeFromDeck(m.id) }
            dismiss()
        }
        .sheet(isPresented: $editingTaste) { TasteView() }
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }
}

/// Everything saved with a swipe to the right.
private struct MyListView: View {
    let open: (MediaMatch) -> Void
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
                    Button { open(m) } label: {
                        Color(white: 0.13)
                            .aspectRatio(2 / 3, contentMode: .fit)
                            .overlay { Poster(url: m.poster) }
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
    let open: (MediaMatch) -> Void
    let play: (MediaMatch) -> Void
    let showList: () -> Void

    @ObservedObject private var taste = Taste.shared
    @AppStorage("deckSwipes") private var swipes = 0
    @State private var burst = 0
    @State private var saved: String?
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
                        VStack(spacing: 14) {
                            Text(filter.emoji)
                                .font(.system(size: 76))
                                .phaseAnimator([false, true]) { v, up in
                                    v.offset(y: up ? -16 : 6).rotationEffect(.degrees(up ? 8 : -8))
                                } animation: { _ in .easeInOut(duration: 0.4) }
                            Text(filter == .all ? "בוחר בשבילך…" : "מחפש \(filter.title) בשבילך…").foregroundStyle(.secondary)
                        }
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
            .overlay { if burst > 0 { EmojiBurst(emoji: filter.emoji).id(burst) } }
            .overlay(alignment: .top) {
                if let saved {
                    Button { showList() } label: {
                        Label("\(saved) נשמר ברשימה שלי", systemImage: "bookmark.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                            .foregroundStyle(.black)
                            .padding(.horizontal, 16)
                            .frame(height: 40)
                            .background(Capsule().fill(.white))
                    }
                    .padding(.horizontal, 30)
                    .padding(.top, 10)
                    .environment(\.layoutDirection, .rightToLeft)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.75), value: saved)
            .environment(\.layoutDirection, .leftToRight)
            if swipes < 6 {
                Text("ימינה 🔖 לרשימה שלי  ·  שמאלה ✕ לא בשבילי  ·  למעלה 🍿 להפעיל")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            buttons
        }
        .padding(.top, 6)
        .task { if taste.deck.isEmpty { await taste.loadDeck(filter) } }
        .onChange(of: filter) { _, f in
            last = nil
            drag = .zero
            burst += 1
            Task { await taste.loadDeck(f) }
        }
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

    private var filters: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(WatchFilter.allCases) { f in
                    Button {
                        Haptics.tick()
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { filter = f }
                    } label: {
                        HStack(spacing: 6) {
                            Text(f.emoji)
                                .scaleEffect(filter == f ? 1.25 : 1)
                                .rotationEffect(.degrees(filter == f ? -10 : 0))
                            Text(f.title)
                        }
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(filter == f ? .black : .white)
                            .padding(.horizontal, 16)
                            .frame(height: 36)
                            .background(Capsule().fill(filter == f ? Color.white : Color.white.opacity(0.1)))
                    }
                    .buttonStyle(TileStyle())
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private func card(_ c: Candidate, depth: Int) -> some View {
        let top = depth == 0
        SwipeCard(candidate: c, drag: top ? drag : .zero)
            .scaleEffect(top ? 1 : 1 - CGFloat(depth) * 0.05)
            .offset(y: top ? 0 : CGFloat(depth) * 14)
            .offset(x: top ? drag.width : 0, y: top ? drag.height * (drag.height < 0 ? 0.9 : 0.3) : 0)
            .rotationEffect(.degrees(top ? Double(drag.width / 22) : 0), anchor: .bottom)
            .allowsHitTesting(top && !leaving)
            .onTapGesture { open(c.match) }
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
        if vote == .want {
            saved = c.match.title
            let mine = c.match.title
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { if saved == mine { saved = nil } }
        }
        // Running low: choose again, now with what was just learned.
        if taste.deck.count < 4 && !taste.loadingDeck { reload() }
    }

    private func reload() { Task { await taste.loadDeck(filter) } }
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
            .overlay(alignment: .top) {
                stamp("🔖 לרשימה שלי", .green).opacity(sideways ? Double(drag.width / 110) : 0)
            }
            .overlay(alignment: .top) {
                stamp("לא בשבילי", .red).opacity(sideways ? Double(-drag.width / 110) : 0)
            }
            .overlay {
                VStack(spacing: 8) {
                    Text("🍿").font(.system(size: 90))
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

    private func stamp(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.system(size: 20, weight: .heavy))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background(Capsule().fill(color))
            .padding(.top, 24)
    }
}

/// A handful of the category's emoji float up over the cards.
private struct EmojiBurst: View {
    let emoji: String
    @State private var go = false

    var body: some View {
        GeometryReader { g in
            ForEach(0..<12, id: \.self) { i in
                let x = g.size.width * (0.06 + 0.08 * CGFloat(i))
                Text(emoji)
                    .font(.system(size: 26 + CGFloat((i * 7) % 5) * 7))
                    .rotationEffect(.degrees(go ? Double((i * 53) % 60 - 30) : 0))
                    .position(x: x, y: go ? g.size.height * (0.05 + 0.05 * CGFloat((i * 3) % 7)) : g.size.height + 40)
                    .opacity(go ? 0 : 1)
                    .animation(.easeOut(duration: 1.1).delay(Double((i * 5) % 12) * 0.035), value: go)
            }
        }
        .allowsHitTesting(false)
        .onAppear { go = true }
    }
}

// MARK: - discovery

private struct DiscoverView: View {
    let open: (MediaMatch) -> Void
    @ObservedObject private var taste = Taste.shared
    @State private var more: [Candidate] = []
    @State private var page = 0
    @State private var loadingMore = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 3)

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                if !taste.wantList.isEmpty { rail("הרשימה שלי", taste.wantList) }
                if taste.rails.isEmpty {
                    ProgressView().controlSize(.large).frame(maxWidth: .infinity).padding(.vertical, 120)
                }
                ForEach(taste.rails) { r in rail(r.title, r.items.map(\.match)) }
                if !taste.rails.isEmpty {
                    Text("עוד לגלות").font(.title3.bold()).padding(.horizontal, 20)
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(more) { c in
                            tile(c.match, width: nil)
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
        .task { await taste.loadRails() }
    }

    private func rail(_ title: String, _ items: [MediaMatch]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title3.bold()).lineLimit(1).padding(.horizontal, 20)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(items) { m in tile(m, width: 116) }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .frame(height: 206)
        }
    }

    private func tile(_ m: MediaMatch, width: CGFloat?) -> some View {
        Button { open(m) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Color(white: 0.13)
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .overlay { Poster(url: m.poster) }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
            more += await taste.more(page: page).filter { !known.contains($0.id) }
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
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("חיפוש סרט או סדרה שראית", text: $query)
                    .focused($focused)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                }
            }
            .padding(.horizontal, 18)
            .frame(height: 50)
            .glassKey(Capsule())
            .padding(.horizontal, 20)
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
                    .overlay { Poster(url: m.poster) }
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

    var body: some View {
        NavigationStack {
            List {
                NavigationLink {
                    TastePicker(first: false) {}
                        .navigationTitle("סרטים שראיתי")
                        .navigationBarTitleDisplayMode(.inline)
                } label: {
                    Label("הוספת סרטים וסדרות שראיתי", systemImage: "plus.circle.fill")
                }
                section("אהבתי", .liked)
                section("רוצה לראות", .want)
                section("ראיתי, סביר", .seen)
                section("לא אהבתי", .disliked)
                section("לא עניין אותי", .skip)
            }
            .navigationTitle("הטעם שלי")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("סיום") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func section(_ title: String, _ vote: Taste.Vote) -> some View {
        let items = taste.entries.filter { $0.vote == vote }.sorted { $0.date > $1.date }
        if !items.isEmpty {
            Section("\(title) · \(items.count)") {
                ForEach(items) { e in
                    HStack(spacing: 12) {
                        Poster(url: e.match.poster)
                            .frame(width: 34, height: 51)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                        Text(e.match.title).lineLimit(1)
                        Spacer()
                        Menu {
                            Button("אהבתי") { taste.set(.liked, for: e.match) }
                            Button("סביר") { taste.set(.seen, for: e.match) }
                            Button("לא אהבתי") { taste.set(.disliked, for: e.match) }
                            Button("מחיקה", role: .destructive) { taste.set(nil, for: e.match) }
                        } label: { Image(systemName: "ellipsis.circle").font(.title3) }
                    }
                    .swipeActions {
                        Button("מחיקה", role: .destructive) { taste.set(nil, for: e.match) }
                    }
                }
            }
        }
    }
}
