import SwiftUI
import AVKit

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
    @FocusState private var focused: Bool

    private let rowHeight: CGFloat = 104
    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var showsRecent: Bool { trimmed.isEmpty }

    /// Only as tall as what it shows.
    private var sheetHeight: CGFloat {
        guard path.isEmpty else { return 660 }
        let bar: CGFloat = 78, top: CGFloat = 30
        if showsRecent { return top + (recent.items.isEmpty ? 80 : 262) + bar }
        return top + (results.isEmpty ? 110 : min(CGFloat(results.count), 5) * rowHeight) + bar
    }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                Color.clear.frame(height: 26)
                Spacer(minLength: 0)
                if showsRecent {
                    if recent.items.isEmpty { hint("סרטים שתפעיל יופיעו כאן") } else { recentRail }
                } else if results.isEmpty {
                    hint(searched && !loading ? "לא מצאתי \"\(trimmed)\"" : "מחפש…")
                } else {
                    resultList
                }
                searchBar
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: MediaMatch.self) { m in
                TitlePage(match: m, busy: flow.showing != nil) { flow.ask(m) }
            }
            .task(id: trimmed) { await live() }
        }
        .playFlow(flow) { dismiss() }
        .presentationDetents([.height(sheetHeight)])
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

    // MARK: recent

    private var recentRail: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("אחרונים").font(.title3.bold())
                Spacer()
                Button("ניקוי") { withAnimation { recent.clear() } }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 22)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(recent.items) { m in
                        recentTile(m)
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
            .frame(height: 198)
        }
        .padding(.bottom, 8)
    }

    private func recentTile(_ m: MediaMatch) -> some View {
        Button { open(m) } label: {
            Color(white: 0.16)
                .frame(width: 132, height: 198)
                .overlay { Poster(url: m.poster) }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.1)))
        }
        .buttonStyle(TileStyle())
        .overlay(alignment: .bottomLeading) { playButton(m, size: 42).padding(8) }
        .contextMenu {
            Button { flow.ask(m) } label: { Label("הפעלה", systemImage: "play.fill") }
            Button(role: .destructive) {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    if let i = recent.items.firstIndex(where: { $0.id == m.id }) { recent.remove(at: IndexSet(integer: i)) }
                }
            } label: { Label("מחיקה", systemImage: "trash") }
        }
        .accessibilityLabel(m.title)
    }

    private func playButton(_ m: MediaMatch, size: CGFloat) -> some View {
        Button {
            focused = false
            flow.ask(m)
        } label: {
            Image(systemName: "play.fill")
                .font(.system(size: size * 0.4, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: size, height: size)
                .background(Circle().fill(.white))
                .shadow(color: .black.opacity(0.35), radius: 6, y: 2)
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
            Poster(url: m.poster)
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
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("שם הסרט או הסדרה", text: $query)
                .focused($focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .onSubmit { focused = false; Task { await full() } }
            if loading { ProgressView() }
            if !query.isEmpty {
                Button {
                    Haptics.click()
                    query = ""
                    focused = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 20))
                        .foregroundStyle(.secondary)
                        .frame(width: 40, height: 40)
                }
                .accessibilityLabel("ניקוי הכל")
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .frame(height: 54)
        .glassKey(Capsule())
        .contentShape(Capsule())
        .onTapGesture { focused = true }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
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
    let play: () -> Void

    @State private var overview: String?
    @State private var backdrop: URL?
    @State private var facts: [String] = []
    @State private var rating: Double = 0
    @State private var genres = ""
    @State private var loaded = false
    @State private var trailer: Trailer?
    @State private var showTrailer = false
    @ObservedObject private var taste = Taste.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Poster(url: backdrop ?? match.poster)
                    .frame(height: 200)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(alignment: .bottomLeading) {
                        Poster(url: match.poster)
                            .frame(width: 80, height: 120)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .shadow(radius: 10)
                            .padding(14)
                    }
                Text(match.title).font(.title2.bold())
                HStack(spacing: 8) {
                    if rating > 0 {
                        Label(String(format: "%.1f", rating), systemImage: "star.fill").foregroundStyle(.yellow)
                    }
                    Text(([match.year, match.type == "series" ? "סדרה" : "סרט"].compactMap { $0 } + facts).joined(separator: " · "))
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
                if !genres.isEmpty { Text(genres).font(.subheadline).foregroundStyle(.secondary) }
                actions
                if let overview {
                    Text(overview).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                } else if loaded {
                    Text("אין תקציר זמין.").foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
        .sharpScrollEdges()
        .safeAreaInset(edge: .bottom) {
            Button {
                Haptics.click()
                play()
            } label: {
                HStack(spacing: 10) {
                    if busy { ProgressView().tint(.black) } else { Image(systemName: "play.fill") }
                    Text(busy ? "מפעיל…" : "הפעלה בטלוויזיה")
                }
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(Capsule().fill(.white))
            }
            .buttonStyle(TileStyle())
            .disabled(busy)
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(isPresented: $showTrailer) {
            if let trailer { TrailerSheet(trailer: trailer, title: match.title) }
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
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Capsule().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(TileStyle())
                .transition(.opacity)
            }
            vote("bookmark.fill", .want, .green, "רוצה לראות")
            vote("hand.thumbsup.fill", .liked, .green, "אהבתי")
            vote("hand.thumbsdown.fill", .disliked, .red, "לא אהבתי")
            if trailer == nil { Spacer(minLength: 0) }
        }
    }

    private func vote(_ symbol: String, _ v: Taste.Vote, _ color: Color, _ name: String) -> some View {
        let on = taste.vote(for: match) == v
        return Button {
            Haptics.tick()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { taste.set(on ? nil : v, for: match) }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(on ? .black : .white)
                .frame(width: 46, height: 46)
                .background(Circle().fill(on ? color : Color.white.opacity(0.12)))
        }
        .buttonStyle(TileStyle())
        .accessibilityLabel(name)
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
        guard let d = await TMDB.get(path + "?language=he-IL") else { return }
        withAnimation(.easeOut(duration: 0.3)) {
            if let b = d["backdrop_path"] as? String { backdrop = URL(string: "https://image.tmdb.org/t/p/w780\(b)") }
            if let o = d["overview"] as? String, !o.isEmpty { overview = o }
            rating = d["vote_average"] as? Double ?? 0
            genres = (d["genres"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }.joined(separator: " · ")
            if let m = d["runtime"] as? Int, m > 0 { facts = ["\(m) דק׳"] }
            if let n = d["number_of_seasons"] as? Int, n > 0 { facts = [n == 1 ? "עונה אחת" : "\(n) עונות"] }
        }
        if overview == nil, let en = await TMDB.get(path + "?language=en-US"),
           let o = en["overview"] as? String, !o.isEmpty { overview = o }
    }
}

struct VideoResultView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @State private var saved = false

    var body: some View {
        NavigationStack {
            VideoPlayer(player: AVPlayer(url: url))
                .background(Color.black)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("סגירה") { dismiss() } }
                    ToolbarItem(placement: .primaryAction) { ShareLink(item: url) }
                    ToolbarItem(placement: .bottomBar) {
                        Button(saved ? "נשמר בתמונות ✓" : "שמירה בתמונות") {
                            UISaveVideoAtPathToSavedPhotosAlbum(url.path, nil, nil, nil)
                            saved = true
                        }
                        .disabled(saved)
                    }
                }
        }
        .preferredColorScheme(.dark)
    }
}

/// How to use Siri + the auto-play option.
struct SiriSettings: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var library = MovieLibrary.shared
    @State private var showSearch = false

    var body: some View {
        Form {
            Section {
                Button { showSearch = true } label: {
                    Label("חיפוש והפעלה של סרט עכשיו", systemImage: "magnifyingglass")
                }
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
            } footer: {
                Text("השלט פותח את דף הסרט ב-Nuvio (בלי לסגור אותו). עם זיהוי במסך הוא מחכה שכפתור \"נגן\" יופיע – גם אם הדף נטען לאט – ולוחץ. בלי זיהוי הוא לוחץ אחרי ההמתנה שנקבעה. כדי ש-Nuvio לא ישאל \"מי צופה?\": ב-Nuvio ← הגדרות ← מתקדם ← \"זכירת הפרופיל האחרון\".")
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
}
#endif
