import SwiftUI
import AVKit

/// Search a movie/series and play it in Nuvio on the TV. Everything grows from the bottom,
/// where the thumb is: the search box, then the best match (or the latest search) above it.
struct MovieSearchView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [MediaMatch] = []
    @State private var loading = false
    @State private var searched = false
    @State private var playing: String?
    @ObservedObject private var recent = RecentTitles.shared
    @FocusState private var focused: Bool

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var showsRecent: Bool { trimmed.isEmpty }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if showsRecent && recent.items.isEmpty {
                    hint("הסרטים שתפעיל יופיעו כאן")
                } else if !showsRecent && results.isEmpty && searched && !loading {
                    hint("לא מצאתי \"\(trimmed)\"")
                } else {
                    list
                }
                if showsRecent && !recent.items.isEmpty {
                    HStack {
                        Text("חיפושים אחרונים").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Button("נקה") { withAnimation { recent.clear() } }.font(.footnote)
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 8)
                }
                searchBar
            }
            .navigationTitle("חיפוש סרט")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("סגירה") { dismiss() } } }
            .task(id: trimmed) { await live() }
        }
        .preferredColorScheme(.dark)
    }

    /// Upside down (and each row turned back), so it starts at the bottom and scrolls up.
    private var list: some View {
        List {
            if showsRecent {
                ForEach(recent.items) { m in
                    Button { play(m) } label: { recentRow(m) }.scaleEffect(y: -1)
                }
                .onDelete { recent.remove(at: $0) }
            } else {
                ForEach(results) { m in
                    Button { play(m) } label: { resultRow(m) }.scaleEffect(y: -1)
                }
            }
        }
        .listStyle(.plain)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .scaleEffect(y: -1)
        .clipped()
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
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
                    Text("🧹").font(.system(size: 22)).frame(width: 40, height: 40)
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

    private func resultRow(_ m: MediaMatch) -> some View {
        HStack(spacing: 12) {
            Poster(url: m.poster)
                .frame(width: 46, height: 69)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 3) {
                Text(m.title).font(.headline).foregroundStyle(.primary)
                Text([m.year, m.type == "series" ? "סדרה" : "סרט"].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                if let o = m.overview, !o.isEmpty {
                    Text(o).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer()
            if playing == m.id { ProgressView() } else {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(Color.accentColor)
            }
        }
    }

    private func recentRow(_ m: MediaMatch) -> some View {
        HStack(spacing: 14) {
            Poster(url: m.poster)
                .frame(width: 54, height: 81)
                .clipShape(RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 6) {
                if let logo = m.logo {
                    AsyncImage(url: logo) { img in
                        img.resizable().aspectRatio(contentMode: .fit)
                    } placeholder: {
                        Text(m.title).font(.headline).foregroundStyle(.primary)
                    }
                    .frame(maxWidth: 170, maxHeight: 44, alignment: .leading)
                } else {
                    Text(m.title).font(.headline).foregroundStyle(.primary)
                }
                Text([m.year, m.type == "series" ? "סדרה" : "סרט"].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if playing == m.id { ProgressView() } else {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(Color.accentColor)
            }
        }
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

    private func play(_ m: MediaMatch) {
        playing = m.id
        MovieLibrary.shared.addFavorite(m)   // next time Siri knows it by name
        RecentTitles.shared.add(m)
        Task {
            await MediaLauncher.play(m)
            playing = nil
            dismiss()
        }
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
