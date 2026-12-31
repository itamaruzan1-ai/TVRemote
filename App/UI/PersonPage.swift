import SwiftUI

/// A few lines of a text, and the rest when it is asked for.
struct MoreText: View {
    let text: String
    var more = "הצג עוד"
    var less = "הצג פחות"
    @State private var whole = false
    @State private var short: CGFloat = 0       // its height now, and in full
    @State private var tall: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text).lineSpacing(4).lineLimit(whole ? nil : 4).fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { short = $0 }
                .background(alignment: .top) {
                    Text(text).lineSpacing(4).fixedSize(horizontal: false, vertical: true).hidden().accessibilityHidden(true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
                }
            if whole || tall > short + 4 {
                Button {
                    Haptics.tick()
                    withAnimation(.easeInOut(duration: 0.28)) { whole.toggle() }
                } label: {
                    Text(whole ? less : more).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.65)).frame(minHeight: 30).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Someone who plays in films, as far as is known.
struct Person {
    struct Role: Identifiable { let match: MediaMatch, date: String, popularity: Double; var id: String { match.id } }
    var hebrew: String?
    var english: String?
    var bio: String?
    var wikipedia = false           // the text is from there
    var best: [MediaMatch] = []
    var movies: [Role] = []
    var series: [Role] = []
    fileprivate var pictures: [URL] = []

    @MainActor private static var known: [Int: Person] = [:]
    @MainActor static func ready(_ id: Int) -> Person? { known[id] }

    /// Hebrew names that were found once; the row of actors in a title shows them too.
    static func name(_ id: Int) -> String? { (UserDefaults.standard.dictionary(forKey: "peopleNames") as? [String: String])?["\(id)"] }
    private static func remember(_ name: String, _ id: Int) {
        var all = UserDefaults.standard.dictionary(forKey: "peopleNames") as? [String: String] ?? [:]
        if all.count > 1500 { all.removeAll() }
        all["\(id)"] = name
        UserDefaults.standard.set(all, forKey: "peopleNames")
    }

    /// Tells what it has as it comes: the films first, the texts after them.
    @MainActor static func load(_ id: Int, tell: (Person) -> Void) async {
        var found: [String: Any]?, pause = 1.5
        for _ in 0..<8 {
            found = await TMDB.get("/person/\(id)?language=he-IL&append_to_response=combined_credits,images,external_ids")
            guard found == nil, !Task.isCancelled else { break }
            try? await Task.sleep(nanoseconds: UInt64(pause * 1_000_000_000))
            pause = min(12, pause * 1.7)
        }
        guard let d = found, !Task.isCancelled else { return }
        var p = Person()
        let name = d["name"] as? String ?? ""
        let aliases = (d["also_known_as"] as? [String] ?? []).first(where: HebrewText.isHebrew)
        if HebrewText.isHebrew(name) { p.hebrew = name } else { p.english = name; p.hebrew = Self.name(id) ?? aliases }
        p.roles((d["combined_credits"] as? [String: Any]) ?? [:])
        let faces = ((d["images"] as? [String: Any])?["profiles"] as? [[String: Any]] ?? []).compactMap { $0["file_path"] as? String }
        let main = d["profile_path"] as? String
        // Behind the round picture another one, where there is one.
        p.pictures = ([faces.first { $0 != main }, main].compactMap { $0 }).compactMap { URL(string: "https://image.tmdb.org/t/p/w780\($0)") }
        if let b = d["biography"] as? String, !b.isEmpty { p.bio = b }
        tell(p)

        async let abroad = TMDB.get("/person/\(id)?language=en-US")
        var wiki: String?
        if let q = (d["external_ids"] as? [String: Any])?["wikidata_id"] as? String, !q.isEmpty, q.allSatisfy({ $0.isLetter || $0.isNumber }),
           let e = ((await json("https://www.wikidata.org/w/api.php?action=wbgetentities&format=json&props=labels%7Csitelinks&languages=he&sitefilter=hewiki&ids=\(q)"))?["entities"] as? [String: Any])?[q] as? [String: Any] {
            if !HebrewText.isHebrew(name), let he = ((e["labels"] as? [String: Any])?["he"] as? [String: Any])?["value"] as? String, HebrewText.isHebrew(he) { p.hebrew = he }
            wiki = ((e["sitelinks"] as? [String: Any])?["hewiki"] as? [String: Any])?["title"] as? String
        }
        let en = await abroad
        if let n = en?["name"] as? String, !HebrewText.isHebrew(n) { p.english = n }
        if let h = p.hebrew { remember(h, id) }
        tell(p)
        if p.bio == nil, let wiki, let page = wiki.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
           let s = await json("https://he.wikipedia.org/api/rest_v1/page/summary/\(page)"), s["type"] as? String == "standard", let text = s["extract"] as? String, text.count > 40 {
            p.bio = text
            p.wikipedia = true
        }
        if p.bio == nil, let b = en?["biography"] as? String, !b.isEmpty {
            let start = beginning(b)
            p.bio = await HebrewText.translate(start) ?? start
        }
        guard !Task.isCancelled else { return }
        if known.count > 60 { known.removeAll() }
        known[id] = p
        tell(p)
    }

    /// The first sentences: enough for a page, and light for the translation.
    private static func beginning(_ s: String) -> String {
        var out = ""
        s.enumerateSubstrings(in: s.startIndex..., options: .bySentences) { part, _, _, stop in
            guard let part else { return }
            if !out.isEmpty, out.count + part.count > 650 { stop = true } else { out += part }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func json(_ address: String) async -> [String: Any]? {
        guard let u = URL(string: address) else { return nil }
        var r = URLRequest(url: u, timeoutInterval: 8)
        r.setValue("Popcorn/1.0 (personal app)", forHTTPHeaderField: "User-Agent")
        guard let (d, a) = try? await URLSession.shared.data(for: r), (a as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONSerialization.jsonObject(with: d) as? [String: Any]
    }

    @MainActor private mutating func roles(_ credits: [String: Any]) {
        var list = credits["cast"] as? [[String: Any]] ?? []
        if list.isEmpty { list = credits["crew"] as? [[String: Any]] ?? [] }
        var met = Set<String>(), worth: [(MediaMatch, Double)] = []
        for d in list {
            guard let c = Candidate(d) else { continue }
            // Talk shows, news and prizes, where people are only themselves.
            let part = (d["character"] as? String ?? "").lowercased()
            if part.hasPrefix("self") || part.contains("himself") || part.contains("herself") || !c.genres.filter({ [10767, 10763].contains($0) }).isEmpty { continue }
            guard met.insert(c.match.id).inserted else { continue }
            let role = Role(match: c.match, date: c.date, popularity: c.popularity)
            let large: Bool
            if c.match.type == "series" { series.append(role); large = (d["episode_count"] as? Int ?? 0) > 5 } else { movies.append(role); large = (d["order"] as? Int ?? 99) < 5 }
            worth.append((c.match, Double(c.votes + 1) * (large ? 1 : 0.2)))
        }
        best = worth.sorted { $0.1 > $1.1 }.prefix(10).map(\.0)
    }
}

// MARK: - looking for someone by name

extension Person {
    struct Hit: Identifiable, Hashable { let id: Int; let name: String; let face: URL; let known: Double }

    /// Up to eight. `sure`: the words are really a name, and not a film that somebody's name resembles.
    @MainActor static func search(_ q: String) async -> (list: [Hit], sure: Bool) {
        guard let text = q.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return ([], false) }
        let words = q.lowercased().split(separator: " ").map(String.init), hebrew = HebrewText.isHebrew(q)
        let found = (await TMDB.get("/search/person?language=he-IL&query=\(text)"))?["results"] as? [[String: Any]] ?? []
        guard !Task.isCancelled else { return ([], false) }
        var hits = found.compactMap { hit($0) }
        // Names that were seen here in Hebrew already.
        let mine = UserDefaults.standard.dictionary(forKey: "peopleNames") as? [String: String] ?? [:]
        func fits(_ name: String) -> Bool {
            let n = name.lowercased().split(whereSeparator: { " -".contains($0) })
            return words.allSatisfy { w in n.contains { $0.hasPrefix(w) } }
        }
        var ids: [Int] = []
        if hebrew { ids = mine.filter { fits($0.value) }.compactMap { Int($0.key) } }
        // TMDB knows few names in Hebrew. Wikidata knows most, and under which number they stand there.
        if hebrew, words.count >= 2, !hits.contains(where: { $0.known > 1 }), ids.isEmpty { ids = await numbers(text) }
        for id in ids.prefix(5) where !hits.contains(where: { $0.id == id }) {
            if let d = await TMDB.get("/person/\(id)?language=he-IL"), let h = hit(d) { hits.insert(h, at: 0) }
        }
        guard !Task.isCancelled else { return ([], false) }
        let sure = !ids.isEmpty || hits.contains { h in h.known > 0.8 && (fits(h.name) || (hebrew && words.count >= 2)) }
        return (Array(hits.sorted { (ids.contains($0.id) ? 1 : 0, $0.known) > (ids.contains($1.id) ? 1 : 0, $1.known) }.prefix(8)), sure)
    }

    @MainActor private static func hit(_ d: [String: Any]) -> Hit? {
        guard let id = d["id"] as? Int, let n = d["name"] as? String, d["adult"] as? Bool != true, let path = d["profile_path"] as? String,
              let face = URL(string: "https://image.tmdb.org/t/p/w185\(path)") else { return nil }
        return Hit(id: id, name: HebrewText.isHebrew(n) ? n : name(id) ?? n, face: face, known: d["popularity"] as? Double ?? 0)
    }

    private static func numbers(_ text: String) async -> [Int] {
        let base = "https://www.wikidata.org/w/api.php?format=json&"
        guard let s = await json(base + "action=wbsearchentities&language=he&uselang=he&type=item&limit=5&search=\(text)")?["search"] as? [[String: Any]] else { return [] }
        let ids = s.compactMap { $0["id"] as? String }
        guard !ids.isEmpty, let e = await json(base + "action=wbgetentities&props=claims&ids=\(ids.joined(separator: "%7C"))")?["entities"] as? [String: Any] else { return [] }
        return ids.compactMap { id -> Int? in
            // P4985: the number of a person in TMDB.
            let claims = (e[id] as? [String: Any])?["claims"] as? [String: Any]
            let value = (((claims?["P4985"] as? [[String: Any]])?.first?["mainsnak"] as? [String: Any])?["datavalue"] as? [String: Any])?["value"] as? String
            return value.flatMap { Int($0) }
        }
    }
}

/// Round faces in a row, each opening its person.
struct PeopleRow: View {
    let people: [Person.Hit]
    let open: (PersonPage.Visit) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(people) { a in
                    let place = "face.search.\(a.id)"
                    Button { open(.init(id: a.id, name: a.name, face: a.face, source: place)) } label: {
                        VStack(spacing: 7) {
                            Poster(url: a.face).frame(width: Pad.size(72), height: Pad.size(72)).clipShape(Circle())
                                .overlay(Circle().strokeBorder(.white.opacity(0.12), lineWidth: 0.7))
                                .spot(place)
                            Text(a.name).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.9)).lineLimit(2).multilineTextAlignment(.center)
                        }
                        .frame(width: Pad.size(80))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(TileStyle())
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
        .frame(height: Pad.size(72) + 46)
    }
}

/// The page of an actor, over the title it was opened from: the round picture flies here and back.
struct PersonPage: View {
    struct Visit: Equatable {
        let id: Int
        let name: String
        let face: URL
        let source: String
    }
    private enum Order: String, CaseIterable { case popular = "פופולריות", year = "שנת יציאה" }

    let visit: Visit
    let busy: Bool
    let play: (MediaMatch, Episode?) -> Void
    let closed: () -> Void

    @State private var p: CGFloat = 0               // 0 in the row of faces, 1 here
    @State private var landed = false
    @State private var from: CGRect?
    @State private var to: CGRect?
    @State private var leaving = false
    @State private var pull: CGFloat = 0
    @State private var atTop = true
    @State private var next: FlightPage.Trip?

    @State private var person: Person?
    @State private var wide: URL?                   // the large picture, once it is here
    @State private var sharp: URL?                  // the round one, sharper
    @State private var kind = "movie"
    @State private var order = Order.popular

    private var page: String { "person.page." + visit.source }
    private var circle: String { "person.face." + visit.source }
    private static var round: CGFloat { Pad.on ? 170 : 124 }

    var body: some View {
        ZStack {
            ZStack {
                ZStack {
                    Color(white: 0.09)
                    Ambient(url: visit.face)
                }
                .ignoresSafeArea()
                .opacity(min(1, p * 1.6))
                content
                    .environment(\.flyingSpot, next?.source)
                    .opacity(max(0, (p - 0.25) / 0.75))
                    .offset(y: (1 - p) * 26)
                BackKey(action: close).opacity(p)
                if !landed, let from {
                    FaceFlyer(url: visit.face, from: from, to: to ?? from, root: Spots.frame(page)?.origin ?? .zero, p: p)
                }
            }
            .background(SpotProbe(id: page).ignoresSafeArea())
            .scaleEffect(1 - 0.07 * pull)
            .swipeBack(moved: { v in withAnimation(v == 0 ? .spring(response: 0.4, dampingFraction: 0.85) : nil) { pull = v } }, close)
            .allowsHitTesting(next == nil)
            .accessibilityHidden(next != nil)
            if let n = next {
                AnyView(FlightPage(trip: n, busy: busy, play: play, closed: { next = nil })).id(n.source)
            }
        }
        .onAppear(perform: open)
        .task { await load() }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(spacing: 4) {
                    hero
                    Text(person?.hebrew ?? visit.name).font(.title.bold()).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.75)
                        .padding(.top, 10).padding(.horizontal, 20)
                        .accessibilityAddTraits(.isHeader)
                    if let e = person?.english, e != (person?.hebrew ?? visit.name) {
                        Text(e).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).padding(.horizontal, 20)
                    }
                }
                .frame(maxWidth: .infinity)
                if let person {
                    if let bio = person.bio {
                        VStack(alignment: .leading, spacing: 4) {
                            MoreText(text: bio, more: "קרא עוד", less: "קרא פחות")
                            if person.wikipedia { Text("מתוך ויקיפדיה").font(.caption2).foregroundStyle(.tertiary) }
                        }
                        .frame(maxWidth: Pad.on ? 860 : .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .transition(.opacity)
                    }
                    if person.best.count > 3 { best(person.best) }
                    works(person)
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 20)
                }
            }
            .padding(.bottom, 40)
            .containerRelativeFrame(.horizontal, alignment: .leading)       // as wide as the screen, whatever is in it
        }
        .ignoresSafeArea(.container, edges: .top)
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top <= 2 } action: { _, top in atTop = top }
        .sharpScrollEdges()
        .contentShape(Rectangle())
        .gesture(PullDown(atTop: atTop, changed: { v in pull = v }, ended: { go in
            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { pull = 0 }
            if go { close() }
        }))
    }

    private var hero: some View {
        Color.clear
            .frame(height: Pad.on ? 520 : 370)
            .overlay(alignment: .top) {
                Poster(url: wide ?? visit.face)
                    .blur(radius: wide == nil ? 30 : 0, opaque: true)
                    .overlay(Color.black.opacity(wide == nil ? 0.35 : 0.12))
            }
            .clipped()
            .mask {
                LinearGradient(stops: [.init(color: .black, location: 0.35), .init(color: .black.opacity(0.8), location: 0.52), .init(color: .black.opacity(0.42), location: 0.7),
                                       .init(color: .black.opacity(0.12), location: 0.87), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottom) {
                Poster(url: sharp ?? visit.face)
                    .frame(width: Self.round, height: Self.round)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.3), lineWidth: 1))
                    .shadow(color: .black.opacity(0.5), radius: 16, y: 6)
                    .opacity(landed ? 1 : 0)
                    .spot(circle)
            }
    }

    private func best(_ list: [MediaMatch]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("מוכר בזכות").font(.title3.bold()).padding(.horizontal, 20)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(list) { m in
                        tile(m, "best", caption: nil).frame(width: Pad.size(132))
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .frame(height: Pad.size(132) * 1.5)
        }
    }

    @ViewBuilder
    private func works(_ person: Person) -> some View {
        let both = !person.movies.isEmpty && !person.series.isEmpty
        let series = both ? kind == "series" : person.movies.isEmpty
        let list = sorted(series ? person.series : person.movies)
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    if both {
                        Picker("סוג", selection: $kind) {
                            Text("סרטים").tag("movie")
                            Text("סדרות").tag("series")
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 220)
                    } else {
                        Text(series ? "סדרות" : "סרטים").font(.title3.bold())
                    }
                    Spacer(minLength: 0)
                    Menu {
                        Picker("מיון", selection: $order) { ForEach(Order.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                    } label: {
                        HStack(spacing: 6) {
                            Text(order.rawValue)
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .bold))
                        }
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                        .padding(.horizontal, 14).frame(height: 36)
                        .clearGlass(Capsule())
                    }
                    .accessibilityLabel("מיון לפי \(order.rawValue)")
                }
                LazyVGrid(columns: Pad.columns(12), spacing: 18) {
                    ForEach(list) { r in tile(r.match, series ? "series" : "movie", caption: r.match.year ?? " ") }
                }
                .animation(.easeInOut(duration: 0.3), value: order)
            }
            .padding(.horizontal, 20)
        }
    }

    private func sorted(_ l: [Person.Role]) -> [Person.Role] {
        switch order {
        case .popular: l.sorted { $0.popularity > $1.popularity }
        case .year: l.sorted { $0.date > $1.date }          // without a date: at the end
        }
    }

    private func tile(_ m: MediaMatch, _ shelf: String, caption: String?) -> some View {
        let place = "\(visit.source)/\(shelf).\(m.id)"
        return Button {
            guard next == nil, !leaving else { return }
            Haptics.tick()
            next = FlightPage.Trip(match: m, source: place, corner: 12, points: Pad.size(115))
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Color(white: 0.13)
                    .aspectRatio(2 / 3, contentMode: .fit)
                    .overlay { Poster(url: m.poster, points: Pad.size(115)) }
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .spot(place)
                if let caption {
                    Text(m.title).font(.caption.weight(.medium)).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
                    Text(caption).font(.caption2).foregroundStyle(.white.opacity(0.5)).padding(.top, -3)
                }
            }
        }
        .buttonStyle(TileStyle())
        .accessibilityLabel(m.title)
    }

    private func load() async {
        Task {
            if let u = URL(string: visit.face.absoluteString.replacingOccurrences(of: "/w185/", with: "/h632/")), await Pictures.shared.load(u) != nil { sharp = u }
        }
        if let known = Person.ready(visit.id) { person = known; kind = known.series.count > known.movies.count ? "series" : "movie"; return await picture(known) }
        await Person.load(visit.id) { new in
            let first = person == nil
            withAnimation(.easeOut(duration: 0.3)) { person = new }
            if first {
                kind = new.series.count > new.movies.count ? "series" : "movie"
                Task { await picture(new) }
            }
        }
    }
    private func picture(_ who: Person) async {
        for u in who.pictures where await Pictures.shared.load(u) != nil {
            return withAnimation(.easeOut(duration: 0.4)) { wide = u }
        }
    }

    private func open() {
        from = Spots.frame(visit.source)
        if from == nil { landed = true }
        // The page has to be laid out once before it can tell where its picture is.
        DispatchQueue.main.async {
            DispatchQueue.main.async {
                to = Spots.frame(circle)?.offsetBy(dx: 0, dy: -26)
                withAnimation(.spring(response: 0.5, dampingFraction: 0.86)) { p = 1 } completion: { if !leaving { landed = true } }
            }
        }
    }

    private func close() {
        guard !leaving, next == nil else { return }
        leaving = true
        Haptics.tick()
        from = Spots.frame(visit.source)
        if let now = Spots.frame(circle), landed { to = now }
        landed = from == nil
        withAnimation(.spring(response: 0.44, dampingFraction: 0.88)) { p = 0 } completion: { closed() }
    }
}

/// The round picture on its way.
private struct FaceFlyer: View, Animatable {
    let url: URL
    let from: CGRect
    let to: CGRect
    let root: CGPoint
    var p: CGFloat

    var animatableData: CGFloat {
        get { p }
        set { p = newValue }
    }

    var body: some View {
        let lift = max(0, sin(min(1, max(0, p)) * .pi))
        let w = max(1, (from.width + (to.width - from.width) * p) * (1 + 0.05 * lift))
        GeometryReader { _ in
            Poster(url: url)
                .frame(width: w, height: w)
                .clipShape(Circle())
                .shadow(color: .black.opacity(0.3 + 0.3 * Double(lift)), radius: 10 + 14 * lift, y: 5 + 7 * lift)
                .position(x: from.midX + (to.midX - from.midX) * p - root.x, y: from.midY + (to.midY - from.midY) * p - root.y)
        }
        .ignoresSafeArea()
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(false)
    }
}
