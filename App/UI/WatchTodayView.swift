import SwiftUI

/// Someone comes from outside, from a widget or a notification: to a title, or to the search.
@MainActor
final class Arrival: ObservableObject {
    static let shared = Arrival()
    enum Place: Equatable { case title(MediaMatch), search }
    @Published var place: Place?
}

/// "מה רואים היום?" – wander through the discovery page, or search without leaving it.
struct WatchTodayView: View {
    enum Tab { case discover, search }

    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var taste = Taste.shared
    @StateObject private var flow = PlayFlow()
    @State private var tab: Tab = .discover
    @State private var filter: WatchFilter = .all       // kept here: it outlives a switch between movies and series
    @State private var hub: String?                     // the page of one streaming service
    @State private var brand: String?                   // and of one studio in it
    @State private var intro: Hub?                      // its logo, passing between
    @Namespace private var bar
    @AppStorage("watchKind") private var kind: WatchKind = .movie
    @State private var trip: FlightPage.Trip?
    @State private var who: PersonPage.Visit?           // someone who was searched for by name
    @ObservedObject private var arrival = Arrival.shared
    @State private var path = NavigationPath()
    @State private var editingTaste = false
    @State private var slim = false                     // on the way down the two keys below are only their signs

    var body: some View {
        ZStack {
        NavigationStack(path: $path) {
            ZStack {
                if tab == .discover, let h = Hub.find(hub) {
                    HubView(hub: h, kind: kind, chosen: $hub, brand: $brand, open: open, play: { flow.ask($0) })
                        .id(h.id + kind.rawValue)
                        .transition(.opacity)
                } else if tab == .discover {
                    DiscoverView(kind: kind, filter: $filter, hub: $hub, open: open, play: { flow.ask($0) })
                        .id(kind)
                        .transition(.opacity)
                } else {
                    SearchPage(open: open, person: { v in
                        guard who == nil, trip == nil else { return }
                        Haptics.tick()
                        who = v
                    }, play: { flow.ask($0) }) {
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { tab = .discover }
                    }
                    .swipeBack {
                        Haptics.tick()
                        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { tab = .discover }
                    }
                    .transition(.opacity)
                }
            }
            .environment(\.slimBar, $slim)
            .safeAreaInset(edge: .bottom, spacing: 0) { if tab == .discover { tabs.transition(.opacity) } }
            .navigationTitle(tab == .discover ? "מה רואים היום?" : "חיפוש")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if tab == .discover {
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
            .navigationDestination(for: String.self) { _ in MyListView(open: open) }
        }
        .environment(\.flyingSpot, trip?.source ?? who?.source)
        .accessibilityHidden(trip != nil || who != nil)
        .allowsHitTesting(trip == nil && who == nil)
        if let w = who {
            PersonPage(visit: w, busy: flow.showing != nil, play: { flow.ask($0, episode: $1, always: $1 != nil) }, closed: { who = nil })
                .id(w.source)
        }
        if let t = trip {
            FlightPage(trip: t, busy: flow.showing != nil,
                       play: { flow.ask($0, episode: $1, always: $1 != nil) }, closed: { trip = nil })
                .id(t.source)
        }
        if let i = intro {
            HubIntro(hub: i, icon: HubMarks.shared.tapped.icon, from: HubMarks.shared.tapped.frame) { withAnimation(.easeOut(duration: 0.2)) { intro = nil } }
                .id(i.id)
                .transition(.asymmetric(insertion: .identity, removal: .opacity))
        }
        }
        .onChange(of: hub) { _, now in
            brand = nil
            intro = Hub.find(now)
        }
        .interactiveDismissDisabled(trip != nil)        // from a title, a pull goes back to the list
        .playFlow(flow) { dismiss() }
        .onChange(of: arrival.place, initial: true) { _, p in
            guard let p else { return }
            arrival.place = nil
            editingTaste = false
            who = nil
            switch p {
            case .title(let m): trip = .init(match: m, source: "arrival." + UUID().uuidString, corner: 12, points: Pad.size(115))
            case .search:
                trip = nil
                path = NavigationPath()
                tab = .search
            }
        }
        .sheet(isPresented: $editingTaste) { TasteView() }
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }

    /// Discovery on the right, search on the left.
    private var tabs: some View {
        HStack {
            tabButton("גילוי", "safari.fill", .discover)
            Spacer()
            tabButton("חיפוש", "magnifyingglass", .search)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 6)
        .background {
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.88), location: 0.55),
                                   .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
                .opacity(slim ? 0 : 1)
                .allowsHitTesting(false)
        }
    }

    private func tabButton(_ title: String, _ symbol: String, _ t: Tab) -> some View {
        Button {
            guard tab != t else {
                // From a category or a service, back to the first page.
                if t == .discover, filter != .all || hub != nil {
                    Haptics.tick()
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                        filter = .all
                        brand = nil
                        hub = nil
                        slim = false
                    }
                    return
                }
                if slim { Haptics.tick(); withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) { slim = false } }
                return
            }
            Haptics.tick()
            withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) { tab = t }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                if !slim { Text(title).fixedSize().transition(.opacity) }
            }
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(tab == t && !slim ? .black : .white)
            .padding(.horizontal, slim ? 0 : 20)
            .frame(width: slim ? 44 : nil, height: slim ? 44 : 50)
            .background { if tab == t { Capsule().fill(.white).opacity(slim ? 0 : 1).matchedGeometryEffect(id: "tab", in: bar) } }
            .background(Capsule().fill(Color(white: 0.17).opacity(slim ? 0.8 : 1)))       // solid: titles pass behind it
            .clipShape(Capsule())
            .frame(height: 50)                  // the page itself doesn't move when they shrink
            .contentShape(Rectangle())
        }
        .buttonStyle(TileStyle())
        .accessibilityLabel(title)
        .accessibilityAddTraits(tab == t ? .isSelected : [])
    }

    /// The poster that was tapped flies into the title page.
    private func open(_ m: MediaMatch, from source: String) {
        guard trip == nil else { return }
        Haptics.tick()
        let show = source.hasPrefix("show")
        trip = .init(match: m, source: source, corner: show ? 24 : 12, points: Pad.size(show ? 190 : 115))
    }
}

private struct SlimBarKey: EnvironmentKey { static let defaultValue: Binding<Bool> = .constant(false) }
private extension EnvironmentValues {
    var slimBar: Binding<Bool> { get { self[SlimBarKey.self] } set { self[SlimBarKey.self] = newValue } }
}

/// Going down makes the keys below small, and a little way back up brings them back, wherever in the page that is.
private struct SlimsBar: ViewModifier {
    private struct Place: Equatable { var y: CGFloat; var end: CGFloat }
    private final class Way { var y: CGFloat = 0, turn: CGFloat = 0 }
    @Environment(\.slimBar) private var slim
    @State private var way = Way()

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Place.self) { g in
                Place(y: g.contentOffset.y + g.contentInsets.top,
                      end: g.contentSize.height + g.contentInsets.top + g.contentInsets.bottom - g.containerSize.height)
            } action: { _, new in
                guard new.y > 40 else { way.y = new.y; way.turn = new.y; return set(false) }
                guard new.y < new.end else { return }                   // the bounce at the end is not a way up
                let step = new.y - way.y
                // Where the direction last changed: the way is measured from there.
                if step * (way.y - way.turn) < 0 { way.turn = way.y }
                way.y = new.y
                if new.y - way.turn > 50 { set(true) } else if way.turn - new.y > 30 { set(false) }
            }
            .onAppear { way.y = 0; way.turn = 0; set(false) }
    }

    private func set(_ on: Bool) {
        guard slim.wrappedValue != on else { return }
        withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) { slim.wrappedValue = on }
    }
}

/// Everything saved with a swipe to the right.
private struct MyListView: View {
    @Environment(\.dismiss) private var dismiss
    let open: (MediaMatch, String) -> Void
    @ObservedObject private var taste = Taste.shared
    private let columns = Pad.columns(12)

    var body: some View {
        ScrollView {
            if taste.wantList.isEmpty {
                VStack(spacing: 12) {
                    Text("🔖").font(.system(size: 60))
                    Text("הרשימה ריקה").font(.headline)
                    Text("הסימנייה ליד כל סרט שומרת אותו כאן").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 140)
            }
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(taste.wantList) { m in
                    Button { open(m, "list" + m.id) } label: {
                        Color(white: 0.13)
                            .aspectRatio(2 / 3, contentMode: .fit)
                            .overlay { Poster(url: m.poster, points: Pad.size(115)) }
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .spot("list" + m.id)
                    }
                    .buttonStyle(TileStyle())
                    .contextMenu {
                        Button("הסרה מהרשימה", role: .destructive) { withAnimation { taste.set(nil, for: m) } }
                    }
                }
            }
            .padding(20)
        }
        .gesture(EdgeBack(edge: .left, moved: { _ in }) { dismiss() })      // the right side is the phone's own
        .navigationTitle("הרשימה שלי")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The poster's own colors, soft and dark, behind the cards.
struct Ambient: View {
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

/// Drag to put the categories and the shelves in order; the eye hides one.
private struct ArrangeDiscovery: View {
    enum Part { case categories, shelves }

    @Environment(\.dismiss) private var dismiss
    @State var part: Part = .categories
    @AppStorage("filterOrder") private var filterOrder = ""
    @AppStorage("filterHidden") private var filterHidden = ""
    @AppStorage(Shelves.orderKey) private var shelfOrder = ""
    @AppStorage(Shelves.hiddenKey) private var shelfHidden = ""

    private struct Item: Identifiable { let id: String; let emoji: String?; let title: String; let fixed: Bool }

    private var items: [Item] {
        part == .categories
            ? WatchFilter.arranged(order: filterOrder, hidden: "").map { Item(id: $0.rawValue, emoji: $0.emoji, title: $0.title, fixed: $0 == .all) }
            : Shelves.order.map { Item(id: $0, emoji: nil, title: Shelves.title($0), fixed: false) }
    }
    private var order: Binding<String> { part == .categories ? $filterOrder : $shelfOrder }
    private var hidden: Binding<String> { part == .categories ? $filterHidden : $shelfHidden }
    private var off: Set<String> { Set(hidden.wrappedValue.split(separator: ",").map(String.init)) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(items) { f in row(f) }
                        .onMove { from, to in
                            var list = items.map(\.id)
                            list.move(fromOffsets: from, toOffset: to)
                            order.wrappedValue = list.joined(separator: ",")
                        }
                } footer: {
                    Text(part == .categories ? "השורה למעלה בעמוד הגילוי. גוררים מהפסים, והעין מסתירה."
                                             : "המדפים בעמוד הגילוי, מתחת ל\"פופולרי היום\". כותר שמתאים לשני מדפים מופיע בעליון.")
                }
            }
            .environment(\.editMode, .constant(.active))
            .safeAreaInset(edge: .top, spacing: 0) {
                Picker("", selection: $part) {
                    Text("קטגוריות").tag(Part.categories)
                    Text("מדפים").tag(Part.shelves)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
            }
            .navigationTitle("סידור הגילוי")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("איפוס") { withAnimation { order.wrappedValue = ""; hidden.wrappedValue = "" } }
                }
                ToolbarItem(placement: .confirmationAction) { Button("סיום") { dismiss() } }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }

    private func row(_ f: Item) -> some View {
        HStack(spacing: 14) {
            if let e = f.emoji { Text(e).font(.title3) }
            Text(f.title)
            Spacer()
            if !f.fixed {
                Button {
                    Haptics.tick()
                    var o = off
                    if o.remove(f.id) == nil { o.insert(f.id) }
                    withAnimation { hidden.wrappedValue = o.sorted().joined(separator: ",") }
                } label: {
                    Image(systemName: off.contains(f.id) ? "eye.slash" : "eye")
                        .foregroundStyle(off.contains(f.id) ? .secondary : Color.accentColor)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 40, height: 34)
                }
                .buttonStyle(.borderless)
            }
        }
        .opacity(off.contains(f.id) ? 0.45 : 1)
    }
}

// MARK: - search

/// Search inside the same page: posters that fly to their page like everywhere here.
private struct SearchPage: View {
    let open: (MediaMatch, String) -> Void
    let person: (PersonPage.Visit) -> Void
    let play: (MediaMatch) -> Void
    let close: () -> Void

    @ObservedObject private var recent = RecentTitles.shared
    @ObservedObject private var favorites = Favorites.shared
    @State private var query = ""
    @State private var found: [MediaMatch] = []
    @State private var people: [Person.Hit] = []
    @State private var named = false            // the words are someone's name
    @State private var loading = false
    @State private var searched = ""
    @State private var silent = false           // the net doesn't answer
    @FocusState private var focused: Bool

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private let columns = Pad.columns(12)

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if trimmed.count >= 2 {
                        if silent {
                            VStack(spacing: 10) {
                                Image(systemName: "wifi.exclamationmark").font(.system(size: 34, weight: .light))
                                Text("אין חיבור לאינטרנט. מנסה שוב…")
                            }
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 120)
                        } else if !found.isEmpty || !people.isEmpty {
                            if named { faces }
                            if !found.isEmpty { grid("", found) }
                            if !named { faces }
                        } else if searched == trimmed && !loading {
                            Text("לא מצאתי \"\(trimmed)\"")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 120)
                        }
                    } else {
                        if !favorites.items.isEmpty { grid("מועדפים", favorites.items) }
                        let rest = recent.items.filter { !favorites.contains($0) }
                        if !rest.isEmpty { grid("אחרונים", rest, drop: { m in if let m { recent.remove(m) } else { recent.clear() } }) }
                    }
                }
                .padding(.vertical, 14)
                .animation(.easeOut(duration: 0.2), value: found)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.immediately)
            .sharpScrollEdges()
            HStack(spacing: 10) {
                BottomSearchField(prompt: "סרט, סדרה או שחקן", text: $query, focused: $focused, loading: loading) { focused = false }
                if !focused {
                    Button {
                        Haptics.click()
                        close()
                    } label: { RoundX() }
                    .buttonStyle(TileStyle())
                    .accessibilityLabel("חזרה לגילוי")
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.32, dampingFraction: 0.78), value: focused)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { focused = true } }
        .task(id: trimmed) {
            let q = trimmed
            silent = false
            guard q.count >= 2 else { found = []; people = []; loading = false; return }
            loading = true
            try? await Task.sleep(nanoseconds: 160_000_000)
            guard !Task.isCancelled else { return }
            var r = await MediaLauncher.liveSearch(q)
            // No answer is not "nothing found": it is asked again until the net is back.
            while r == nil, !Task.isCancelled {
                silent = true
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                guard !Task.isCancelled else { return }
                r = await MediaLauncher.liveSearch(q)
            }
            guard !Task.isCancelled else { return }
            silent = false
            if let r { found = r }
            searched = q
            loading = false
        }
        .task(id: trimmed) {
            // The people come on their own; the films don't wait for them.
            let q = trimmed
            guard q.count >= 3 else { people = []; return }
            try? await Task.sleep(nanoseconds: 320_000_000)
            guard !Task.isCancelled else { return }
            let r = await Person.search(q)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { people = r.list; named = r.sure }
        }
    }

    @ViewBuilder private var faces: some View {
        if !people.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("אנשים").font(.title3.bold()).padding(.horizontal, 20)
                PeopleRow(people: people) { focused = false; person($0) }
            }
        }
    }

    private func grid(_ title: String, _ items: [MediaMatch], drop: ((MediaMatch?) -> Void)? = nil) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if !title.isEmpty {
                HStack {
                    Text(title).font(.title3.bold())
                    if let drop {
                        Spacer(minLength: 8)
                        ClearKey(title: title) { drop(nil) }
                    }
                }
            }
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(items) { m in
                    PosterTile(match: m, spot: "search" + title + m.id, width: nil, caption: caption(m), drop: drop.map { d in { d(m) } },
                               open: { focused = false; open(m, "search" + title + m.id) }, play: { play(m) })
                }
            }
        }
        .padding(.horizontal, 20)
    }

    /// In search a movie and a series can carry the same name.
    private func caption(_ m: MediaMatch) -> String {
        [m.type == "series" ? "סדרה" : "סרט", m.year].compactMap { $0 }.joined(separator: " · ")
    }
}

/// A poster with its name; holding it plays, saves or tells more.
/// "עונה חדשה" at the foot of a poster.
private struct NewLabel: View {
    let id: String
    let size: CGFloat
    var text: String?
    @ObservedObject private var novelty = Novelty.shared

    var body: some View {
        if let text = text ?? novelty.labels[id] {
            Text(text)
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, size * 0.75)
                .padding(.vertical, size * 0.32)
                .background(UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6, style: .continuous).fill(Color(red: 0.82, green: 0.13, blue: 0.17)))
                .transition(.opacity)
        }
    }
}

private struct PosterTile: View {
    let match: MediaMatch
    let spot: String
    let width: CGFloat?
    var caption: String?
    var label: String?              // "6 בינואר"
    var drop: (() -> Void)?         // off this shelf
    let open: () -> Void
    let play: () -> Void
    @ObservedObject private var taste = Taste.shared

    /// "!" at the end of a Hebrew title must not jump to its beginning.
    private static func sided(_ s: String) -> String {
        s.range(of: "\\p{Hebrew}", options: .regularExpression) == nil ? s : "\u{2067}" + s + "\u{2069}"
    }

    var body: some View {
        let saved = taste.vote(for: match) == .want
        Button(action: open) {
            VStack(alignment: .leading, spacing: 6) {
                Color(white: 0.13)
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .overlay { Poster(url: match.poster, points: Pad.size(115)) }
                    .overlay(alignment: .bottom) { NewLabel(id: match.id, size: 11, text: label) }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .spot(spot)
                VStack(alignment: .leading, spacing: 1) {
                    Text(Self.sided(match.title)).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                    if let caption { Text(caption).font(.caption2).foregroundStyle(.white.opacity(0.5)) }
                }
            }
            .frame(width: width)
        }
        .buttonStyle(TileStyle())
        .contextMenu {
            Button(action: play) { Label("הפעלה בטלוויזיה", systemImage: "play.fill") }
            Button { withAnimation { taste.set(saved ? nil : .want, for: match) } } label: {
                Label(saved ? "הסרה מהרשימה" : "שמירה לרשימה", systemImage: "bookmark")
            }
            Button(action: open) { Label("תקציר וטריילר", systemImage: "info.circle") }
            if let drop { Button(role: .destructive) { withAnimation { drop() } } label: { Label("הסרה מכאן", systemImage: "trash") } }
        }
    }
}

// MARK: - shelves

/// One shelf: a title and a row of posters. In a ranking each poster has its number behind it.
private struct RailRow: View {
    let id: String
    let title: String
    let items: [MediaMatch]
    var logo: URL?
    var badge: String?
    var symbol: String?
    var places: [String: Int] = [:]
    var labels: [String: String] = [:]
    var drop: ((MediaMatch?) -> Void)?          // one title off the shelf, or all of them
    let open: (MediaMatch, String) -> Void
    let play: (MediaMatch) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if let symbol { Image(systemName: symbol).font(.title3) }
                if let badge {
                    ChannelBadge(logo: logo, number: badge)
                } else if let logo {
                    Poster(url: logo)
                        .frame(width: 30, height: 30)
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                Text(title).font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.8)
                if let drop {
                    Spacer(minLength: 8)
                    ClearKey(title: title) { drop(nil) }
                }
            }
            .padding(.horizontal, 20)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(items) { m in
                        numbered(m)
                            .scrollTransition(axis: .horizontal) { v, phase in
                                v.scaleEffect(phase.isIdentity ? 1 : 0.88).opacity(phase.isIdentity ? 1 : 0.5)
                            }
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .frame(height: Pad.size(174) + 32)
        }
        .task(id: items.first?.id) { Self.ahead(items.prefix(14)) }
        .task(id: places) { await Novelty.shared.look(items.filter { places[$0.id] != nil }) }
    }

    /// The posters of a shelf before it is on the screen.
    static func ahead(_ l: some Sequence<MediaMatch>) { Pictures.shared.ahead(l.compactMap { Poster.address($0.poster, Pad.size(116)) }) }

    @ViewBuilder private func numbered(_ m: MediaMatch) -> some View {
        if let place = places[m.id] {
            HStack(alignment: .top, spacing: -18) {          // a little of the digit is behind the poster
                tile(m).zIndex(1)
                OutlineNumber(number: place, height: Pad.size(112)).padding(.top, Pad.size(58))
            }
        } else {
            tile(m)
        }
    }

    private func tile(_ m: MediaMatch) -> some View {
        PosterTile(match: m, spot: id + m.id, width: Pad.size(116), label: labels[m.id], drop: drop.map { d in { d(m) } }, open: { open(m, id + m.id) }, play: { play(m) })
    }
}

// MARK: - a page for one service

/// The services' own icons. The chosen one stands out, and a tap on it goes back.
private struct ServiceRow: View {
    let kind: WatchKind
    @Binding var chosen: String?
    @State private var logos: [String: URL] = [:]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach(Hub.all) { h in
                        Button {
                            Haptics.tick()
                            HubMarks.shared.tapped = (logos[h.id], Spots.frame("hub" + h.id))
                            withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { chosen = chosen == h.id ? nil : h.id }
                        } label: {
                            ZStack {
                                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(h.tint)
                                if let l = logos[h.id] {
                                    Poster(url: l, points: 62)
                                } else {
                                    Text(h.title).font(.system(size: 12, weight: .bold)).foregroundStyle(.white).minimumScaleFactor(0.6).padding(4)
                                }
                            }
                            .frame(width: Pad.size(62), height: Pad.size(62))
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .spot("hub" + h.id)
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(.white.opacity(chosen == h.id ? 0.95 : 0.14), lineWidth: chosen == h.id ? 2.5 : 1))
                            .opacity(chosen == nil || chosen == h.id ? 1 : 0.55)
                        }
                        .buttonStyle(TileStyle())
                        .id(h.id)
                        .accessibilityLabel(h.title)
                        .accessibilityAddTraits(chosen == h.id ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .onAppear { if let chosen { proxy.scrollTo(chosen, anchor: .center) } }
        }
        .task {
            logos = Taste.savedLogos(kind)
            logos = await Taste.shared.hubLogos(kind)
            await Pictures.shared.keep(logos.values.flatMap { l in [185, 342].compactMap { Poster.sized(l, $0) } })
            await HubMarks.shared.load()
        }
    }
}

/// One streaming service, arranged like its own app: leaders, brands, shelves.
private struct HubView: View {
    let hub: Hub
    let kind: WatchKind
    @Binding var chosen: String?
    @Binding var brand: String?
    let open: (MediaMatch, String) -> Void
    let play: (MediaMatch) -> Void

    @State private var page: Taste.HubPage?
    @State private var front: String?
    @State private var pull: CGFloat = 0            // a swipe back on its way

    private var brands: [Hub.Brand] { hub.brands.filter { $0.source(kind) != nil } }
    private var inside: Hub.Brand? { brands.first { $0.id == brand } }
    private let columns = Pad.columns(10)

    var body: some View {
        VStack(spacing: 0) {
            top
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    if let page, page.ten.isEmpty {
                        Text("אין כרגע חיבור לרשימות של \(hub.title)").foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity).padding(.top, 120)
                    } else {
                        Showcase(title: page?.title ?? inside?.title ?? hub.title, items: page?.ten ?? [], front: $front, open: open, play: play)
                    }
                    if inside == nil && !brands.isEmpty { tiles }
                    ForEach(page?.rails ?? []) { r in
                        RailRow(id: r.id, title: r.title, items: r.items.map(\.match), open: open, play: play)
                    }
                    if inside == nil, let note = page?.note {
                        Text(note).font(.caption2).foregroundStyle(.white.opacity(0.4)).padding(.horizontal, 20)
                    }
                }
                .padding(.vertical, 10)
            }
            .modifier(SlimsBar())
            .id(brand)                      // a brand starts from its top
            .transition(.opacity)
            .scrollIndicators(.hidden)
            .sharpScrollEdges()
            .scaleEffect(1 - 0.06 * pull)
            .opacity(1 - 0.45 * pull)
        }
        .contentShape(Rectangle())
        .swipeBack(moved: { v in withAnimation(v == 0 ? .spring(response: 0.4, dampingFraction: 0.85) : nil) { pull = v } }, goBack)
        .background {
            LinearGradient(stops: [.init(color: hub.tint, location: 0), .init(color: hub.tint.opacity(0.35), location: 0.45), .init(color: .clear, location: 0.85)],
                           startPoint: .top, endPoint: .bottom)
                .background(Color.black)
                .ignoresSafeArea()
        }
        .task(id: brand) {
            page = nil
            front = nil
            let p = await Taste.shared.hub(hub, brand: inside, kind)
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.6, dampingFraction: 0.82)) {
                page = p
                front = p.ten.first?.id
            }
            RailRow.ahead(p.rails.flatMap { $0.items.prefix(5).map(\.match) })
        }
    }

    /// From a studio to its service, and from there to discovery.
    private func goBack() {
        Haptics.tick()
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { if inside != nil { brand = nil } else { chosen = nil } }
    }

    /// Back, and the other services beside it.
    private var top: some View {
        HStack(spacing: 0) {
            Button(action: goBack) {
                Image(systemName: "chevron.backward")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(.white.opacity(0.14)))
            }
            .buttonStyle(TileStyle())
            .padding(.leading, 20)
            .accessibilityLabel(inside != nil ? "חזרה ל-\(hub.title)" : "חזרה לגילוי")
            ServiceRow(kind: kind, chosen: $chosen)
        }
        .padding(.vertical, 8)
    }

    private var tiles: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(brands) { b in
                Button {
                    Haptics.tick()
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { brand = b.id }
                } label: { BrandTile(brand: b, kind: kind) }
                    .buttonStyle(TileStyle())
            }
        }
        .padding(.horizontal, 20)
    }
}

/// A studio's name in white on a quiet tile.
private struct BrandTile: View {
    let brand: Hub.Brand
    let kind: WatchKind
    @State private var image: UIImage?
    @State private var scene: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom))
            if let scene {
                Color.clear.overlay { Image(uiImage: scene).resizable().aspectRatio(contentMode: .fill) }
                    .overlay(LinearGradient(colors: [.black.opacity(0.38), .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .transition(.opacity)
            }
            if let image {
                Image(uiImage: image).renderingMode(brand.colored ? .original : .template).resizable().aspectRatio(contentMode: .fit)
                    .foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 16)
            } else {
                Text(brand.title).font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7).shadow(color: .black.opacity(0.7), radius: 5).padding(8)
            }
        }
        .frame(height: 66)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.white.opacity(0.14)))
        .task { if let u = await Taste.shared.brandLogo(brand) { image = await Pictures.shared.load(u) } }
        .task(id: kind) {
            guard let u = await Taste.shared.brandScene(brand, kind), let i = await Pictures.shared.load(u) else { return }
            withAnimation(.easeOut(duration: 0.3)) { scene = i }
        }
        .accessibilityLabel(brand.title)
    }
}

// MARK: - discovery

/// What is popular today in a turning row of posters, categories to wander through, and shelves.
/// Everything here can be played on the TV with one tap (or by holding a poster).
private struct DiscoverView: View {
    let kind: WatchKind
    @Binding var filter: WatchFilter
    @Binding var hub: String?
    let open: (MediaMatch, String) -> Void
    let play: (MediaMatch) -> Void

    @ObservedObject private var taste = Taste.shared
    @AppStorage("filterOrder") private var order = ""
    @AppStorage("filterHidden") private var hiddenFilters = ""
    @Namespace private var pill
    @State private var hot: [Candidate] = []
    @State private var front: String?
    @State private var list: [Candidate] = []
    @State private var box: [Candidate] = []            // the box office, among the Israeli films
    @State private var israel: [Taste.Rail] = []        // the shelves of the Israeli series
    @State private var dubbed: [Taste.Rail] = []       // of the dubbed ones: known, new, by years
    @State private var page = 0
    @State private var loading = false
    @State private var ended = false
    @State private var run = 0
    @State private var arranging = false

    private let columns = Pad.columns(12)
    private var home: Bool { filter == .all }
    @State private var own: WatchFilter?            // what was chosen on this page itself
    /// The turning row: today's ten, or the ten leaders of the chosen category.
    private var leaders: [Candidate] { home ? hot : Array(list.prefix(10)) }
    private var grid: [Candidate] {
        if home { return list }
        let shelf = Set(boxShelf.map(\.id) + ownRails.flatMap { $0.items.map(\.id) })
        return list.dropFirst(10).filter { !shelf.contains($0.id) }
    }
    private var ownRails: [Taste.Rail] { list.isEmpty ? [] : filter == .israeli ? israel : filter == .dubbed ? dubbed : [] }
    /// Without the ones that lead right above it.
    private var boxShelf: [Candidate] {
        guard filter == .israeli, kind == .movie, !list.isEmpty else { return [] }
        let led = Set(leaders.map(\.id))
        return Array(box.filter { !led.contains($0.id) }.prefix(18))
    }

    var body: some View {
        VStack(spacing: 0) {
            if !home { chips.padding(.vertical, 8).transition(.opacity) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 22) {
                    Showcase(title: home ? (kind == .movie ? "10 הסרטים המובילים היום" : "10 הסדרות המובילות היום") : filter == .israeli && kind == .series ? "חמים עכשיו" : "\(filter.emoji) \(filter.title) – המובילים",
                             items: leaders, front: $front, open: open, play: play)
                        .id("show" + filter.rawValue)
                    if home {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("שירותי הסטרימינג").font(.title3.bold()).padding(.horizontal, 20)
                            ServiceRow(kind: kind, chosen: $hub)
                        }
                        GenreCards(kind: kind, filters: WatchFilter.arranged(order: order, hidden: hiddenFilters).filter { $0 != .all },
                                   arrange: { arranging = true }) { f in
                            withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) { choose(f) }
                        }
                        shelves
                    }
                    if boxShelf.count >= 3 { rail("box", "שוברי הקופות", boxShelf.map(\.match)) }
                    ForEach(ownRails) { r in rail(r.id, r.title, r.items.map(\.match), logo: r.logo, badge: r.badge) }
                    if !grid.isEmpty || !home {
                        Text(home ? "עוד לגלות" : "הכול ב\(filter.title)").font(.title3.bold()).padding(.horizontal, 20)
                    }
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(grid) { c in
                            tile(c.match, in: "more", width: nil)
                                .onAppear { if c.id == grid.last?.id { loadMore() } }
                        }
                        if grid.isEmpty && !home && !ended {
                            ForEach(0..<6, id: \.self) { _ in Shimmer(corner: 12).aspectRatio(2 / 3, contentMode: .fit) }
                        }
                    }
                    .padding(.horizontal, 20)
                    if !ended && !taste.rails.isEmpty {
                        ProgressView().frame(maxWidth: .infinity).onAppear { loadMore() }
                    }
                }
                .padding(.vertical, 10)
            }
            .modifier(SlimsBar())
            .id(filter)                     // another category starts from its top
            .transition(.opacity)
            .scrollIndicators(.hidden)
            .sharpScrollEdges()
        }
        .background { Ambient(url: (leaders.first { $0.id == front } ?? leaders.first)?.match.poster) }
        .task {
            await leadersOfToday()
        }
        .task(id: ownRails.map(\.id)) { RailRow.ahead(ownRails.flatMap { $0.items.prefix(5).map(\.match) }) }
        // Back after a few hours, or after the net was gone.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            Task {
                await leadersOfToday()
                await taste.loadRails(kind)
            }
        }
        .onAppear { if !home && list.isEmpty { loadMore() } }
        .task(id: filter) {
            if filter == .dubbed, dubbed.isEmpty {
                let shelves = await taste.dubbedShelves(kind)
                withAnimation(.easeOut(duration: 0.3)) { dubbed = shelves }
            }
            guard filter == .israeli else { return }
            if kind == .movie {
                if box.isEmpty { box = await taste.boxOffice() }
                if israel.isEmpty {
                    let shelves = await taste.israeliFilmYears()
                    withAnimation(.easeOut(duration: 0.3)) { israel = shelves }
                }
            } else if israel.isEmpty {
                let shelves = await taste.israeliShelves()
                withAnimation(.easeOut(duration: 0.3)) { israel = shelves }
            }
        }
        .task { await taste.loadRails(kind) }
        .sheet(isPresented: $arranging, onDismiss: { Task { await taste.loadRails(kind) } }) { ArrangeDiscovery() }
        .onChange(of: filter) { _, f in if f != own { choose(f) } }        // from the key below
        .onChange(of: hiddenFilters) { _, now in if now.split(separator: ",").contains(Substring(filter.rawValue)) { choose(.all) } }
    }

    private func leadersOfToday() async {
        var h = await taste.hot(kind), wait = 1.0
        while h.isEmpty, !Task.isCancelled {
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            wait = min(15, wait * 2)
            h = await taste.hot(kind)
        }
        guard !Task.isCancelled, h.map(\.id) != hot.map(\.id) else { return }
        withAnimation(.spring(response: 0.6, dampingFraction: 0.82)) {
            hot = h
            if home { front = h.first?.id }
        }
    }
    private func refresh() async {
        taste.stale(kind)
        await leadersOfToday()
        await taste.loadRails(kind)
    }

    // MARK: categories

    private var chips: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    Button { arranging = true } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 46, height: 38)
                            .background(Capsule().fill(Color.white.opacity(0.1)))
                    }
                    .buttonStyle(TileStyle())
                    .accessibilityLabel("סידור הקטגוריות")
                    ForEach(WatchFilter.arranged(order: order, hidden: hiddenFilters)) { f in
                        Button {
                            guard filter != f else { return }
                            Haptics.tick()
                            withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
                                choose(f)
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
                            .background { if filter == f { Capsule().fill(.white).matchedGeometryEffect(id: "pill", in: pill) } }
                        }
                        .buttonStyle(TileStyle())
                        .id(f.id)
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .onAppear { if !home { proxy.scrollTo(filter.id, anchor: .center) } }
        }
    }

    private func choose(_ f: WatchFilter) {
        own = f
        filter = f
        list = []
        page = 0
        run += 1
        ended = false
        loading = false
        front = f == .all ? hot.first?.id : nil
        if f != .all { loadMore() }
    }

    private func loadMore() {
        guard !loading, !ended else { return }
        loading = true
        let f = filter, mine = run
        Task {
            var seen = Set(list.map(\.id)), new: [Candidate] = [], n = page, over = false
            // Much of a page may be on the shelves already, so go on until there is something to show.
            repeat {
                n += 1
                let items = f == .all ? await taste.more(kind, page: n) : await taste.category(f, kind, page: n)
                over = n >= 60 || (f != .all && items.isEmpty)
                new += items.filter { seen.insert($0.id).inserted }
            } while new.count < 12 && !over && n - page < 7
            guard mine == run else { return }        // another category was chosen meanwhile
            withAnimation(.easeOut(duration: 0.3)) {
                list += new
                page = n
                ended = over
                if f != .all && front == nil { front = list.first?.id }
            }
            loading = false
        }
    }

    // MARK: shelves

    @ViewBuilder
    private var shelves: some View {
        let mine = taste.wantList.filter { $0.type == kind.rawValue }
        if taste.rails.isEmpty {
            ForEach(0..<2, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 12) {
                    Shimmer().frame(width: 120, height: 18)
                    HStack(spacing: 12) { ForEach(0..<3, id: \.self) { _ in Shimmer(corner: 12).frame(width: Pad.size(116), height: Pad.size(174)) } }
                }
                .padding(.horizontal, 20)
            }
        }
        if taste.loadingPersonal {
            VStack(alignment: .leading, spacing: 12) {
                Label("נראה לנו שאלה יקלעו לטעמך", systemImage: "hand.thumbsup.fill").font(.title3.bold())
                HStack(spacing: 12) { ForEach(0..<3, id: \.self) { _ in Shimmer(corner: 12).frame(width: Pad.size(116), height: Pad.size(174)) } }
                    .frame(height: Pad.size(174) + 20, alignment: .top)
            }
            .padding(.horizontal, 20)
        }
        ForEach(rows(mine)) { r in
            if r.shelf == "continue" || r.shelf == "athome" {
                WideRow(id: r.id, title: r.title, items: r.items.map { .init(match: $0, line: r.lines[$0.id] ?? "", progress: r.shelf == "continue" ? taste.progress($0) : nil) }, big: r.shelf == "athome", drop: dropping(r), open: open, play: play)
            } else {
                RailRow(id: r.id, title: r.title, items: r.items, logo: r.logo, symbol: r.shelf == "you" ? "hand.thumbsup.fill" : nil, places: r.places,
                        labels: r.shelf == "soon" ? r.lines : [:], drop: dropping(r), open: open, play: play)
            }
        }
    }

    /// Only what was watched can be taken off.
    private func dropping(_ r: Row) -> ((MediaMatch?) -> Void)? {
        guard r.shelf == "continue" || r.shelf == "watched" else { return nil }
        return { m in RecentTitles.shared.takeOff(r.shelf, m, kind: kind) }
    }

    private struct Row: Identifiable {
        let id: String, shelf: String, title: String, logo: URL?, items: [MediaMatch]
        var places: [String: Int] = [:]
        var lines: [String: String] = [:]       // under a wide picture, or the date of what is coming
    }

    /// The shelves from the net and the ones of the phone itself, in the chosen order.
    private func rows(_ mine: [MediaMatch]) -> [Row] {
        let order = Shelves.order, off = Shelves.hidden
        var out = taste.rails.map { r in
            Row(id: r.id, shelf: r.shelf, title: r.title, logo: r.logo, items: r.items.map(\.match),
                places: r.ranked ? Dictionary(r.items.compactMap { c in c.place.map { (c.id, $0) } }) { a, _ in a } : [:],
                lines: r.shelf == "athome" ? Dictionary(r.items.map { ($0.id, Taste.genreLine($0)) }) { a, _ in a }
                    : r.shelf == "soon" ? Dictionary(r.items.map { ($0.id, Novelty.soonText($0.date) ?? "בקרוב") }) { a, _ in a } : [:])
        }
        let begun = taste.resume(kind)
        if !begun.isEmpty {
            out.append(Row(id: "continue" + kind.rawValue, shelf: "continue", title: "המשך צפייה", logo: nil, items: begun.map(\.match),
                           lines: Dictionary(begun.map { ($0.match.id, $0.line) }) { a, _ in a }))
        }
        let seen = taste.watchedLately(kind)
        if seen.count >= 3 { out.append(Row(id: "watched" + kind.rawValue, shelf: "watched", title: "נצפו לאחרונה", logo: nil, items: seen)) }
        if !mine.isEmpty { out.append(Row(id: "mine", shelf: "mine", title: "הרשימה שלי", logo: nil, items: mine)) }
        let again = taste.again(kind)
        if again.count >= 4 { out.append(Row(id: "again" + kind.rawValue, shelf: "again", title: "לצפות שוב", logo: nil, items: again)) }
        func place(_ r: Row) -> Int { order.firstIndex(of: r.shelf) ?? 99 }
        return out.filter { !off.contains($0.shelf) }.enumerated()
            .sorted { (place($0.element), $0.offset) < (place($1.element), $1.offset) }.map(\.element)
    }

    private func rail(_ id: String, _ title: String, _ items: [MediaMatch], logo: URL? = nil, badge: String? = nil, symbol: String? = nil,
                      places: [String: Int] = [:]) -> some View {
        RailRow(id: id, title: title, items: items, logo: logo, badge: badge, symbol: symbol, places: places, open: open, play: play)
    }

    private func tile(_ m: MediaMatch, in rail: String, width: CGFloat?) -> some View {
        PosterTile(match: m, spot: rail + m.id, width: width, open: { open(m, rail + m.id) }, play: { play(m) })
    }
}

/// Large posters that turn as they pass, the front one with its details and a Play button.
/// The logo of a channel. Those are drawn for a white page, so it gets one.
private struct ChannelBadge: View {
    let logo: URL?
    let number: String
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fit).frame(maxWidth: 58, maxHeight: 20)
            } else {
                Text(number).font(.system(size: 16, weight: .heavy, design: .rounded)).foregroundStyle(.black)
            }
        }
        .padding(.horizontal, 7)
        .frame(minWidth: 32)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.white))
        .task(id: logo) { if let logo { image = await Pictures.shared.load(logo) } }
        .accessibilityHidden(true)
    }
}

private struct Showcase: View {
    let title: String
    let items: [Candidate]
    @Binding var front: String?
    let open: (MediaMatch, String) -> Void
    let play: (MediaMatch) -> Void
    @ObservedObject private var taste = Taste.shared

    private let width: CGFloat = Pad.size(190)       // small enough for the first shelf to show below
    private var now: Candidate? { items.first { $0.id == front } ?? items.first }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(.title2.bold()).lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, 20)
            if items.isEmpty {
                Shimmer(corner: 24).frame(width: width, height: width * 1.5).frame(maxWidth: .infinity)
                Shimmer().frame(width: 170, height: 18).frame(maxWidth: .infinity)
            } else {
                cards
                if let now { details(now) }
            }
        }
        // The one that stands in front is the one that will be opened.
        .task(id: now?.id) { if let id = now?.id, let u = Backdrops.shared.url(id) { await Pictures.shared.load(u) } }
        .onChange(of: front) { old, new in if old != nil, new != nil { Haptics.tick() } }
        .task(id: items.map(\.id)) { await Novelty.shared.look(items.map(\.match)) }
    }

    private var cards: some View {
        GeometryReader { g in
            ScrollView(.horizontal) {
                // From the left with the order reversed, so the first is on the right (see the search rail).
                HStack(spacing: Pad.size(88)) {
                    ForEach(Array(items.enumerated()).reversed(), id: \.element.id) { i, c in
                        card(c, place: i + 1)
                            .zIndex(Double(i))      // a number goes behind the next poster too
                            .scrollTransition(.interactive, axis: .horizontal) { v, phase in
                                v.scaleEffect(1 - abs(phase.value) * 0.16)
                                    .rotation3DEffect(.degrees(phase.value * -30), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                                    .brightness(-abs(phase.value) * 0.28)
                            }
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, max(0, (g.size.width - width) / 2), for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $front, anchor: .center)
            .defaultScrollAnchor(.trailing)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .environment(\.layoutDirection, .leftToRight)
        }
        .frame(height: width * 1.5)
    }

    private func card(_ c: Candidate, place: Int) -> some View {
        Button { open(c.match, "show" + c.id) } label: {
            Color(white: 0.13)
                .frame(width: width, height: width * 1.5)
                .overlay { Poster(url: c.match.poster, points: width) }
                .overlay(alignment: .bottom) { NewLabel(id: c.id, size: 14) }
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.14)))
                .spot("show" + c.id)
        }
        .buttonStyle(TileStyle())
        .shadow(color: .black.opacity(0.45), radius: 18, y: 10)
        .background(alignment: .bottomLeading) {
            // A little of it is behind its own poster; the rest fits before the next one.
            let most = Pad.size(150), tall = min(most, most * Pad.size(place > 9 ? 136 : 106) / max(1, OutlineNumber.width(place, height: most)))
            OutlineNumber(number: place, height: tall)
                .offset(x: 24 - OutlineNumber.width(place, height: tall), y: -8)
        }
        .accessibilityLabel("מקום \(place), \(c.match.title)")
    }

    private func details(_ c: Candidate) -> some View {
        let m = c.match, saved = taste.vote(for: m) == .want
        return VStack(spacing: 12) {
            VStack(spacing: 5) {
                NewsLine(match: m)
                Text(m.title).font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.7)
                HStack(spacing: 8) {
                    if c.votes > 20 {
                        Label(String(format: "%.1f", c.rating), systemImage: "star.fill").foregroundStyle(.yellow)
                    }
                    if let y = m.year { Text(y).foregroundStyle(.white.opacity(0.65)) }
                }
                .font(.subheadline.weight(.medium))
            }
            .id(c.id)
            .transition(.asymmetric(insertion: .offset(y: 10).combined(with: .opacity), removal: .opacity))
            HStack(spacing: 10) {
                PlayKey(match: m, play: { play(m) }) {
                    Label("הפעלה בטלוויזיה", systemImage: "play.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 26)
                        .frame(height: 50)
                        .background(Capsule().fill(.white))
                }
                Button {
                    Haptics.tick()
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { taste.set(saved ? nil : .want, for: m) }
                } label: {
                    Image(systemName: saved ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(saved ? .green : .white)
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 50, height: 50)
                        .glassKey(Circle())
                }
                .buttonStyle(TileStyle())
                .accessibilityLabel(saved ? "הסרה מהרשימה" : "שמירה לרשימה")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .animation(.easeOut(duration: 0.25), value: c.id)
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
    private let columns = Pad.columns(12)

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
                    .overlay { Poster(url: m.poster, points: Pad.size(115)) }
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
    private let columns = Pad.columns(12)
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
                        Poster(url: m.poster, points: Pad.size(115))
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
